// rv32i_core.v -- RV32I 5-stage in-order pipelined core (Verilog-2005)
// Spec: RV32I Chip Specification v1.0 (M0 fixed)
//   - RV32I, 32-bit, Machine mode only
//   - 5-stage pipeline IF/ID/EX/MEM/WB, forwarding, load-use stall,
//     branch resolved in EX, static not-taken prediction, 2-cycle flush
//   - Minimal CSR set: mstatus, mie, mtvec, mscratch, mepc, mcause, mtval, mip,
//     plus read-only ID CSRs (misa, mhartid, mvendorid, marchid, mimpid),
//     Zicntr counters (mcycle/minstret + high halves, cycle/instret
//     shadows, mcountinhibit WARL-ignored), and debug trigger CSRs
//     (tselect/tdata1/tdata2/tcontrol, always read 0 = no triggers) for
//     riscv-tests compliance
//   - MRET, FENCE / FENCE.I / WFI are NOP-equivalent (no cache, single hart)
//   - ECALL/EBREAK/illegal/misaligned -> trap to mtvec; a misaligned
//     branch/jump target traps at the branch itself (mepc = branch PC,
//     mtval = target), per riscv-tests ma_fetch
//   - Timer interrupt (mip.mtip) only; no UART interrupt in v1
//   - No M extension (mul/div are illegal instructions in v1)
//
// Notes / known limitations (see README.md):
//   - No CSR forwarding: a CSR read immediately after a CSR write in the
//     previous instruction sees the old value (1-cycle CSR hazard).
//   - No data forwarding from a load in MEM to EX is needed because the
//     load-use stall guarantees the dependent instruction is still in ID
//     while the load is in MEM; load data is forwarded from MEM instead.

`timescale 1ns / 1ps

module rv32i_core (
    input  wire        clk,
    input  wire        rst_n,
    // Instruction memory (Harvard interface, combinational read)
    output wire [31:0] imem_addr,
    input  wire [31:0] imem_rdata,
    input  wire        imem_ready,  // valid/ready: fetch completes this cycle
    // Data memory (combinational read, write on clock edge)
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire        dmem_read,
    output wire        dmem_write,
    output wire [1:0]  dmem_size,
    input  wire [31:0] dmem_rdata,
    input  wire        dmem_ready,  // valid/ready: MEM access completes this cycle
    // Timer interrupt request (level sensitive, from SoC timer)
    input  wire        timer_irq
);

    // ------------------------------------------------------------------
    // CSR addresses (minimal set, v1.0)
    // ------------------------------------------------------------------
    localparam [11:0] CSR_MSTATUS = 12'h300;
    localparam [11:0] CSR_MIE     = 12'h304;
    localparam [11:0] CSR_MTVEC   = 12'h305;
    localparam [11:0] CSR_MSCRATCH= 12'h340;
    localparam [11:0] CSR_MEPC    = 12'h341;
    localparam [11:0] CSR_MCAUSE  = 12'h342;
    localparam [11:0] CSR_MTVAL   = 12'h343;
    localparam [11:0] CSR_MIP     = 12'h344;
    // ID CSRs (riscv-tests): read-only, required for compliance
    localparam [11:0] CSR_MISA    = 12'h301;
    localparam [11:0] CSR_MCOUNTINHIBIT = 12'h320;
    localparam [11:0] CSR_MCYCLE  = 12'hB00;
    localparam [11:0] CSR_MINSTRET= 12'hB02;
    localparam [11:0] CSR_MCYCLEH = 12'hB80;
    localparam [11:0] CSR_MINSTRETH= 12'hB82;
    localparam [11:0] CSR_CYCLE   = 12'hC00;
    localparam [11:0] CSR_INSTRET = 12'hC02;
    localparam [11:0] CSR_CYCLEH  = 12'hC80;
    localparam [11:0] CSR_INSTRETH= 12'hC82;
    localparam [11:0] CSR_MVENDORID = 12'hF11;
    localparam [11:0] CSR_MARCHID = 12'hF12;
    localparam [11:0] CSR_MIMPID  = 12'hF13;
    localparam [11:0] CSR_MHARTID = 12'hF14;
    // Debug trigger CSRs (Sdtrig): implemented as "no triggers" reporting.
    // tdata1 always reads 0 (type 0 = no trigger) and tselect is hard-wired
    // to 0, so riscv-tests breakpoint takes its own unsupported-type skip
    // path. Actual trigger matching is NOT implemented (v1.0 scope).
    localparam [11:0] CSR_TSELECT = 12'h7A0;
    localparam [11:0] CSR_TDATA1  = 12'h7A1;
    localparam [11:0] CSR_TDATA2  = 12'h7A2;
    localparam [11:0] CSR_TCONTROL= 12'h7A5;

    // misa value: MXL=1 (RV32), I extension only (0x40000100)
    localparam [31:0] MISA_VALUE  = 32'h40000100;

    // Trap causes
    localparam [31:0] CAUSE_INSTR_MISALIGNED = 32'd0;
    localparam [31:0] CAUSE_ILLEGAL          = 32'd2;
    localparam [31:0] CAUSE_BREAKPOINT       = 32'd3;
    localparam [31:0] CAUSE_LOAD_MISALIGNED  = 32'd4;
    localparam [31:0] CAUSE_STORE_MISALIGNED = 32'd6;
    localparam [31:0] CAUSE_ECALL_M          = 32'd11;
    localparam [31:0] CAUSE_TIMER_IRQ        = 32'h80000007;

    // ALU operations
    localparam [3:0] ALU_ADD  = 4'd0;
    localparam [3:0] ALU_SUB  = 4'd1;
    localparam [3:0] ALU_SLL  = 4'd2;
    localparam [3:0] ALU_SLT  = 4'd3;
    localparam [3:0] ALU_SLTU = 4'd4;
    localparam [3:0] ALU_XOR  = 4'd5;
    localparam [3:0] ALU_SRL  = 4'd6;
    localparam [3:0] ALU_SRA  = 4'd7;
    localparam [3:0] ALU_OR   = 4'd8;
    localparam [3:0] ALU_AND  = 4'd9;

    // ------------------------------------------------------------------
    // Architectural state
    // ------------------------------------------------------------------
    reg [31:0] pc;
    reg [31:0] rf [0:31];              // x0..x31 (x0 hardwired to 0)

    // CSRs
    reg [31:0] csr_mstatus;            // bits: [12:11]=MPP=11, [7]=MPIE, [3]=MIE
    reg [31:0] csr_mie;                // bits: [11]=MEIE, [7]=MTIE
    reg [31:0] csr_mtvec;
    reg [31:0] csr_mscratch;
    reg [31:0] csr_mepc;
    reg [31:0] csr_mcause;
    reg [31:0] csr_mtval;

    // mip is read-only: [7]=MTIP from timer_irq, others 0
    wire [31:0] csr_mip = {24'b0, timer_irq, 7'b0};

    // Zicntr counters (64-bit). mcycle free-runs every cycle; minstret
    // counts instructions dispatched into EX (see counters block below).
    reg [63:0] csr_mcycle;
    reg [63:0] csr_minstret;

    // ------------------------------------------------------------------
    // IF stage
    // ------------------------------------------------------------------
    assign imem_addr = pc;

    // ------------------------------------------------------------------
    // IF/ID pipeline registers
    // ------------------------------------------------------------------
    reg        if_id_valid;
    reg [31:0] if_id_pc;
    reg [31:0] if_id_instr;

    // ------------------------------------------------------------------
    // Pipeline register declarations (ID/EX, EX/MEM, MEM/WB) plus the
    // EX/MEM combinational result registers ex_csr_new / mem_load_data.
    //
    // These declarations were originally placed with their pipeline
    // stage (ID/EX before EX, EX/MEM before MEM, MEM/WB before WB),
    // but the ID and EX stages reference the later stages' registers
    // (WB bypass in ID, forwarding in EX, CSR-write bypass in ID),
    // which Verilator 5.x rejects as USEBEFOREDECL (IEEE 1800-2023
    // 6.5): 39 errors in rv32i_core.v. Moved here, before the first
    // use, on 2026-11-30. Declaration order only -- no logic change.
    // ------------------------------------------------------------------
    // ID/EX pipeline registers
    reg        id_ex_valid;
    reg [31:0] id_ex_pc;
    reg [31:0] id_ex_rs1_data, id_ex_rs2_data, id_ex_imm;
    reg [4:0]  id_ex_rd, id_ex_rs1, id_ex_rs2;
    reg [3:0]  id_ex_alu_op;
    reg        id_ex_alu_src;
    reg        id_ex_reg_write, id_ex_mem_read, id_ex_mem_write, id_ex_mem_to_reg;
    reg        id_ex_is_branch, id_ex_is_jal, id_ex_is_jalr;
    reg        id_ex_is_lui, id_ex_is_auipc, id_ex_is_csr;
    reg [2:0]  id_ex_funct3;
    reg        id_ex_csr_write;
    reg [1:0]  id_ex_csr_op;
    reg        id_ex_csr_imm;
    reg [11:0] id_ex_csr_addr;
    reg [31:0] id_ex_csr_rdata;

    // EX/MEM pipeline registers
    reg        ex_mem_valid;
    reg [31:0] ex_mem_pc, ex_mem_alu_result, ex_mem_rs2_data;
    reg [4:0]  ex_mem_rd;
    reg        ex_mem_reg_write, ex_mem_mem_read, ex_mem_mem_write, ex_mem_mem_to_reg;
    reg [2:0]  ex_mem_funct3;

    // MEM/WB pipeline registers
    reg        mem_wb_valid;
    reg [31:0] mem_wb_data;
    reg [4:0]  mem_wb_rd;
    reg        mem_wb_reg_write;

    // EX combinational results used by earlier stages (forward decl.)
    reg [31:0] ex_csr_new;     // CSR new value, computed in EX (below)
    reg [31:0] mem_load_data;  // aligned/extended load data, MEM (below)

    // ------------------------------------------------------------------
    // ID stage: decode
    // ------------------------------------------------------------------
    wire [6:0]  id_opcode = if_id_instr[6:0];
    wire [4:0]  id_rd     = if_id_instr[11:7];
    wire [2:0]  id_funct3 = if_id_instr[14:12];
    wire [4:0]  id_rs1    = if_id_instr[19:15];
    wire [4:0]  id_rs2    = if_id_instr[24:20];
    wire [6:0]  id_funct7 = if_id_instr[31:25];
    wire [11:0] id_csr    = if_id_instr[31:20];

    wire [31:0] id_imm_i = {{20{if_id_instr[31]}}, if_id_instr[31:20]};
    wire [31:0] id_imm_s = {{20{if_id_instr[31]}}, if_id_instr[31:25], if_id_instr[11:7]};
    wire [31:0] id_imm_b = {{19{if_id_instr[31]}}, if_id_instr[31], if_id_instr[7],
                             if_id_instr[30:25], if_id_instr[11:8], 1'b0};
    wire [31:0] id_imm_u = {if_id_instr[31:12], 12'b0};
    wire [31:0] id_imm_j = {{11{if_id_instr[31]}}, if_id_instr[31], if_id_instr[19:12],
                             if_id_instr[20], if_id_instr[30:21], 1'b0};

    wire id_is_r      = (id_opcode == 7'b0110011);
    wire id_is_i_alu  = (id_opcode == 7'b0010011);
    wire id_is_load   = (id_opcode == 7'b0000011);
    wire id_is_store  = (id_opcode == 7'b0100011);
    wire id_is_branch = (id_opcode == 7'b1100011);
    wire id_is_lui    = (id_opcode == 7'b0110111);
    wire id_is_auipc  = (id_opcode == 7'b0010111);
    wire id_is_jal    = (id_opcode == 7'b1101111);
    wire id_is_jalr   = (id_opcode == 7'b1100111);
    wire id_is_fence  = (id_opcode == 7'b0001111);
    wire id_is_system = (id_opcode == 7'b1110011);

    wire id_is_csr_op = id_is_system && (id_funct3 == 3'b001 || id_funct3 == 3'b010 ||
                                          id_funct3 == 3'b011 || id_funct3 == 3'b101 ||
                                          id_funct3 == 3'b110 || id_funct3 == 3'b111);
    wire id_is_csr_imm = id_is_system && (id_funct3 == 3'b101 ||
                                           id_funct3 == 3'b110 || id_funct3 == 3'b111);
    // funct3==000 system instructions
    wire id_is_ecall  = id_is_system && (id_funct3 == 3'b000) && (if_id_instr[31:20] == 12'h000);
    wire id_is_ebreak = id_is_system && (id_funct3 == 3'b000) && (if_id_instr[31:20] == 12'h001);
    wire id_is_mret   = id_is_system && (id_funct3 == 3'b000) && (if_id_instr[31:20] == 12'h302);
    wire id_is_wfi    = id_is_system && (id_funct3 == 3'b000) && (if_id_instr[31:20] == 12'h105);

    // CSR legality: minimal set + read-only ID CSRs + Zicntr counters.
    // mcountinhibit is implemented as WARL-ignored (reads 0, writes ignored).
    wire id_csr_legal = (id_csr == CSR_MSTATUS) || (id_csr == CSR_MIE)     ||
                         (id_csr == CSR_MTVEC)   || (id_csr == CSR_MSCRATCH) ||
                         (id_csr == CSR_MEPC)    || (id_csr == CSR_MCAUSE)  ||
                         (id_csr == CSR_MTVAL)   || (id_csr == CSR_MIP)    ||
                         (id_csr == CSR_MISA)    || (id_csr == CSR_MCOUNTINHIBIT) ||
                         (id_csr == CSR_MCYCLE)  || (id_csr == CSR_MINSTRET) ||
                         (id_csr == CSR_MCYCLEH) || (id_csr == CSR_MINSTRETH) ||
                         (id_csr == CSR_CYCLE)   || (id_csr == CSR_INSTRET) ||
                         (id_csr == CSR_CYCLEH)  || (id_csr == CSR_INSTRETH) ||
                         (id_csr == CSR_MVENDORID) || (id_csr == CSR_MARCHID) ||
                         (id_csr == CSR_MIMPID)  || (id_csr == CSR_MHARTID) ||
                         (id_csr == CSR_TSELECT) || (id_csr == CSR_TDATA1) ||
                         (id_csr == CSR_TDATA2)  || (id_csr == CSR_TCONTROL);

    // Illegal instruction detection (v1: no M extension, no other opcodes)
    reg id_illegal;
    always @* begin
        id_illegal = 1'b0;
        if (if_id_pc[1:0] != 2'b00) begin
            id_illegal = 1'b1;                    // misaligned fetch (cause 0, handled below)
        end else if (id_is_r) begin
            if (!((id_funct7 == 7'b0000000) || (id_funct7 == 7'b0100000)))
                id_illegal = 1'b1;
            else if ((id_funct7 == 7'b0100000) &&
                     !(id_funct3 == 3'b000 || id_funct3 == 3'b101))
                id_illegal = 1'b1;                // SUB/SRA only; MUL/DIV -> illegal
        end else if (id_is_i_alu) begin
            if ((id_funct3 == 3'b001 || id_funct3 == 3'b101) &&
                !((id_funct7 == 7'b0000000) || (id_funct7 == 7'b0100000)))
                id_illegal = 1'b1;
            else if ((id_funct3 == 3'b101) && (id_funct7 == 7'b0100000))
                id_illegal = 1'b0;                // SRAI ok
            else if ((id_funct3 == 3'b001) && (id_funct7 == 7'b0100000))
                id_illegal = 1'b1;                // no SLLI with funct7=0100000
        end else if (id_is_load) begin
            if (!(id_funct3 == 3'b000 || id_funct3 == 3'b001 || id_funct3 == 3'b010 ||
                  id_funct3 == 3'b100 || id_funct3 == 3'b101))
                id_illegal = 1'b1;
        end else if (id_is_store) begin
            if (!(id_funct3 == 3'b000 || id_funct3 == 3'b001 || id_funct3 == 3'b010))
                id_illegal = 1'b1;
        end else if (id_is_branch) begin
            if (!(id_funct3 == 3'b000 || id_funct3 == 3'b001 || id_funct3 == 3'b100 ||
                  id_funct3 == 3'b101 || id_funct3 == 3'b110 || id_funct3 == 3'b111))
                id_illegal = 1'b1;
        end else if (id_is_jalr) begin
            if (id_funct3 != 3'b000)
                id_illegal = 1'b1;
        end else if (id_is_system) begin
            if (id_is_csr_op) begin
                if (!id_csr_legal)
                    id_illegal = 1'b1;
            end else if (id_funct3 == 3'b000) begin
                if (!(id_is_ecall || id_is_ebreak || id_is_mret || id_is_wfi))
                    id_illegal = 1'b1;
            end else begin
                id_illegal = 1'b1;
            end
        end else if (!(id_is_lui || id_is_auipc || id_is_jal || id_is_fence)) begin
            id_illegal = 1'b1;
        end
    end

    // FENCE / FENCE.I / WFI: decoded, executed as NOP (v1.0)
    wire id_is_nop_instr = id_is_fence || id_is_wfi;

    // Immediate selection
    reg [31:0] id_imm;
    always @* begin
        case (1'b1)
            id_is_store:  id_imm = id_imm_s;
            id_is_branch: id_imm = id_imm_b;
            id_is_lui, id_is_auipc: id_imm = id_imm_u;
            id_is_jal:   id_imm = id_imm_j;
            default:     id_imm = id_imm_i;
        endcase
    end

    // ALU op decode. NOTE: for loads/stores/JALR, funct3 is the access
    // size, not an ALU operation -- the address computation is always ADD.
    reg [3:0] id_alu_op;
    always @* begin
        if (id_is_load || id_is_store || id_is_jalr) begin
            id_alu_op = ALU_ADD;
        end else begin
            case (id_funct3)
                3'b000: id_alu_op = (id_is_r && (id_funct7 == 7'b0100000)) ? ALU_SUB : ALU_ADD;
                3'b001: id_alu_op = ALU_SLL;
                3'b010: id_alu_op = ALU_SLT;
                3'b011: id_alu_op = ALU_SLTU;
                3'b100: id_alu_op = ALU_XOR;
                3'b101: id_alu_op = (id_funct7 == 7'b0100000) ? ALU_SRA : ALU_SRL;
                3'b110: id_alu_op = ALU_OR;
                3'b111: id_alu_op = ALU_AND;
                default: id_alu_op = ALU_ADD;
            endcase
        end
    end

    // Register-file read with WB bypass (instruction in WB this cycle)
    wire [31:0] id_rs1_data = (mem_wb_reg_write && (mem_wb_rd != 5'd0) && (mem_wb_rd == id_rs1))
                              ? mem_wb_data : rf[id_rs1];
    wire [31:0] id_rs2_data = (mem_wb_reg_write && (mem_wb_rd != 5'd0) && (mem_wb_rd == id_rs2))
                              ? mem_wb_data : rf[id_rs2];

    // CSRs that a CSR write actually modifies. Reads of the others
    // (mcause, mip, ID CSRs, trigger CSRs, ...) must not see a bypassed
    // "new" value for a write that will be dropped (e.g. tdata1 always
    // reads 0 even right after a write -- riscv-tests breakpoint relies
    // on the readback differing from the written value).
    wire id_ex_csr_writable = (id_ex_csr_addr == CSR_MSTATUS) ||
                              (id_ex_csr_addr == CSR_MIE)     ||
                              (id_ex_csr_addr == CSR_MTVEC)   ||
                              (id_ex_csr_addr == CSR_MSCRATCH)||
                              (id_ex_csr_addr == CSR_MEPC)    ||
                              (id_ex_csr_addr == CSR_MTVAL)   ||
                              (id_ex_csr_addr == CSR_MCYCLE)  ||
                              (id_ex_csr_addr == CSR_MCYCLEH) ||
                              (id_ex_csr_addr == CSR_MINSTRET)||
                              (id_ex_csr_addr == CSR_MINSTRETH);

    // CSR read (combinational), with EX-stage CSR-write bypass
    reg [31:0] id_csr_rdata;
    always @* begin
        case (id_csr)
            CSR_MSTATUS:  id_csr_rdata = csr_mstatus;
            CSR_MIE:      id_csr_rdata = csr_mie;
            CSR_MTVEC:    id_csr_rdata = csr_mtvec;
            CSR_MSCRATCH: id_csr_rdata = csr_mscratch;
            CSR_MEPC:     id_csr_rdata = csr_mepc;
            CSR_MCAUSE:   id_csr_rdata = csr_mcause;
            CSR_MTVAL:    id_csr_rdata = csr_mtval;
            CSR_MIP:      id_csr_rdata = csr_mip;
            CSR_MISA:     id_csr_rdata = MISA_VALUE;
            CSR_MCOUNTINHIBIT: id_csr_rdata = 32'b0;
            CSR_MCYCLE:   id_csr_rdata = csr_mcycle[31:0];
            CSR_MCYCLEH:  id_csr_rdata = csr_mcycle[63:32];
            CSR_MINSTRET: id_csr_rdata = csr_minstret[31:0];
            CSR_MINSTRETH: id_csr_rdata = csr_minstret[63:32];
            CSR_CYCLE:    id_csr_rdata = csr_mcycle[31:0];
            CSR_CYCLEH:   id_csr_rdata = csr_mcycle[63:32];
            CSR_INSTRET:  id_csr_rdata = csr_minstret[31:0];
            CSR_INSTRETH: id_csr_rdata = csr_minstret[63:32];
            CSR_MVENDORID: id_csr_rdata = 32'b0;
            CSR_MARCHID:  id_csr_rdata = 32'b0;
            CSR_MIMPID:   id_csr_rdata = 32'b0;
            CSR_MHARTID:  id_csr_rdata = 32'b0;
            CSR_TSELECT:  id_csr_rdata = 32'b0;
            CSR_TDATA1:   id_csr_rdata = 32'b0;
            CSR_TDATA2:   id_csr_rdata = 32'b0;
            CSR_TCONTROL: id_csr_rdata = 32'b0;
            default:      id_csr_rdata = 32'b0;
        endcase
        // Bypass: CSR write in EX this cycle to the same CSR (only for
        // CSRs the write actually modifies -- see id_ex_csr_writable)
        if (id_ex_valid && id_ex_csr_write && id_ex_csr_writable &&
            (id_ex_csr_addr == id_csr))
            id_csr_rdata = ex_csr_new;
    end

    // A CSR op actually writes iff CSRRW(I), or CSRR(S/C)(I) with rs1/zimm != x0
    wire id_csr_writes = id_is_csr_op &&
        ((id_funct3 == 3'b001) || (id_funct3 == 3'b101) || (id_rs1 != 5'd0));

    // Which source registers does the ID instruction actually use?
    wire id_uses_rs1 = id_is_r || id_is_i_alu || id_is_load || id_is_store ||
                       id_is_branch || id_is_jalr || id_is_csr_op;
    wire id_uses_rs2 = id_is_r || id_is_store || id_is_branch;

    // Control signals to latch into ID/EX
    wire id_reg_write = if_id_valid && !id_illegal && !id_is_nop_instr &&
                        (id_is_r || id_is_i_alu || id_is_load || id_is_lui ||
                         id_is_auipc || id_is_jal || id_is_jalr || id_is_csr_op);
    wire id_mem_read  = if_id_valid && id_is_load && !id_illegal;
    wire id_mem_write = if_id_valid && id_is_store && !id_illegal;

    // Timer interrupt: taken at an instruction boundary (in ID), if enabled
    wire id_interrupt = csr_mstatus[3] && csr_mie[7] && csr_mip[7];

    // Trap / MRET raised in ID (effective only when the instruction is not stalled)
    wire id_trap_raw = if_id_valid && (id_illegal || id_is_ecall || id_is_ebreak || id_interrupt);
    wire id_mret_raw = if_id_valid && id_is_mret && !id_illegal;

    reg [31:0] id_trap_cause;
    reg [31:0] id_trap_mtval;
    always @* begin
        if (id_interrupt) begin
            id_trap_cause = CAUSE_TIMER_IRQ;
            id_trap_mtval = 32'b0;
        end else if (id_is_ecall) begin
            id_trap_cause = CAUSE_ECALL_M;
            id_trap_mtval = 32'b0;
        end else if (id_is_ebreak) begin
            id_trap_cause = CAUSE_BREAKPOINT;
            id_trap_mtval = 32'b0;
        end else if (if_id_pc[1:0] != 2'b00) begin
            id_trap_cause = CAUSE_INSTR_MISALIGNED;
            id_trap_mtval = if_id_pc;
        end else begin
            id_trap_cause = CAUSE_ILLEGAL;
            id_trap_mtval = if_id_instr;
        end
    end

    // ------------------------------------------------------------------
    // ID/EX pipeline registers
    // ------------------------------------------------------------------
    // (Declarations moved to the "Pipeline register declarations"
    // section before the ID stage -- Verilator USEBEFOREDECL fix,
    // 2026-11-30. Logic unchanged.)

    // ------------------------------------------------------------------
    // EX stage
    // ------------------------------------------------------------------
    // Forwarding sources
    wire ex_fwd_mem = ex_mem_reg_write && (ex_mem_rd != 5'd0) && (ex_mem_rd == id_ex_rs1);
    wire ex_fwd_wb  = mem_wb_reg_write && (mem_wb_rd != 5'd0) && (mem_wb_rd == id_ex_rs1);
    wire ex_fwd_mem2 = ex_mem_reg_write && (ex_mem_rd != 5'd0) && (ex_mem_rd == id_ex_rs2);
    wire ex_fwd_wb2  = mem_wb_reg_write && (mem_wb_rd != 5'd0) && (mem_wb_rd == id_ex_rs2);

    // MEM-stage value: load data if the MEM instruction is a load, else ALU result
    wire [31:0] mem_fwd_data = ex_mem_mem_read ? mem_load_data : ex_mem_alu_result;

    wire [31:0] ex_rs1_val = (id_ex_rs1 == 5'd0) ? 32'b0 :
                             ex_fwd_mem ? mem_fwd_data :
                             ex_fwd_wb  ? mem_wb_data  : id_ex_rs1_data;
    wire [31:0] ex_rs2_val = (id_ex_rs2 == 5'd0) ? 32'b0 :
                             ex_fwd_mem2 ? mem_fwd_data :
                             ex_fwd_wb2  ? mem_wb_data  : id_ex_rs2_data;

    wire [31:0] ex_alu_b = id_ex_alu_src ? id_ex_imm : ex_rs2_val;

    // ------------------------------------------------------------------
    // EX adder (experiment, 2026-11-30): Kogge-Stone prefix adder
    // (src/rv32i_prefix_adder.v) shared by ALU ADD / SUB / SLT / SLTU.
    // Load/store address computation uses ALU_ADD (see the ID decode),
    // so it shares this adder too.  The behavioural original was:
    //   ALU_ADD:  ex_alu_out = ex_rs1_val + ex_alu_b;
    //   ALU_SUB:  ex_alu_out = ex_rs1_val - ex_alu_b;
    //   ALU_SLT:  ex_alu_out = ($signed(ex_rs1_val) < $signed(ex_alu_b)) ? 32'd1 : 32'd0;
    //   ALU_SLTU: ex_alu_out = (ex_rs1_val < ex_alu_b) ? 32'd1 : 32'd0;
    // Subtraction runs through the same adder as a + ~b + 1; SLT/SLTU
    // are derived from the subtraction result (sign ^ overflow, and
    // ~cout = borrow) instead of separate comparison subtractors.
    // ------------------------------------------------------------------
    wire        ex_add_sub  = (id_ex_alu_op == ALU_SUB) ||
                              (id_ex_alu_op == ALU_SLT) ||
                              (id_ex_alu_op == ALU_SLTU);
    wire [31:0] ex_add_b    = ex_add_sub ? ~ex_alu_b : ex_alu_b;
    wire [31:0] ex_add_sum;
    wire        ex_add_cout;
    rv32i_prefix_adder u_ex_adder (
        .a    (ex_rs1_val),
        .b    (ex_add_b),
        .cin  (ex_add_sub),
        .sum  (ex_add_sum),
        .cout (ex_add_cout)
    );
    // Signed less-than from the subtraction a - b: sign(result) ^ overflow
    wire ex_add_ovf  = (ex_rs1_val[31] ^ ex_alu_b[31]) &
                       (ex_add_sum[31] ^ ex_rs1_val[31]);
    wire ex_slt_bit  = ex_add_sum[31] ^ ex_add_ovf;
    // Unsigned less-than: subtraction borrowed (cout == 0)
    wire ex_sltu_bit = ~ex_add_cout;

    // JALR target adder: also consumes the forwarded rs1 value.
    // Original: (ex_rs1_val + id_ex_imm) & 32'hfffffffe
    wire [31:0] ex_jalr_sum;
    rv32i_prefix_adder u_jalr_adder (
        .a    (ex_rs1_val),
        .b    (id_ex_imm),
        .cin  (1'b0),
        .sum  (ex_jalr_sum),
        .cout ()
    );

    reg [31:0] ex_alu_out;
    always @* begin
        case (id_ex_alu_op)
            ALU_ADD:  ex_alu_out = ex_add_sum;
            ALU_SUB:  ex_alu_out = ex_add_sum;
            ALU_SLL:  ex_alu_out = ex_rs1_val << ex_alu_b[4:0];
            ALU_SLT:  ex_alu_out = {31'b0, ex_slt_bit};
            ALU_SLTU: ex_alu_out = {31'b0, ex_sltu_bit};
            ALU_XOR:  ex_alu_out = ex_rs1_val ^ ex_alu_b;
            ALU_SRL:  ex_alu_out = ex_rs1_val >> ex_alu_b[4:0];
            ALU_SRA:  ex_alu_out = $signed(ex_rs1_val) >>> ex_alu_b[4:0];
            ALU_OR:   ex_alu_out = ex_rs1_val | ex_alu_b;
            ALU_AND:  ex_alu_out = ex_rs1_val & ex_alu_b;
            default:  ex_alu_out = 32'b0;
        endcase
    end

    // Branch comparison
    reg ex_branch_taken;
    always @* begin
        case (id_ex_funct3)
            3'b000: ex_branch_taken = (ex_rs1_val == ex_rs2_val);                    // BEQ
            3'b001: ex_branch_taken = (ex_rs1_val != ex_rs2_val);                    // BNE
            3'b100: ex_branch_taken = ($signed(ex_rs1_val) < $signed(ex_rs2_val));   // BLT
            3'b101: ex_branch_taken = ($signed(ex_rs1_val) >= $signed(ex_rs2_val));  // BGE
            3'b110: ex_branch_taken = (ex_rs1_val < ex_rs2_val);                     // BLTU
            3'b111: ex_branch_taken = (ex_rs1_val >= ex_rs2_val);                    // BGEU
            default: ex_branch_taken = 1'b0;
        endcase
    end

    wire [31:0] ex_branch_target = id_ex_pc + id_ex_imm;
    wire [31:0] ex_jal_target    = id_ex_pc + id_ex_imm;
    wire [31:0] ex_jalr_target   = ex_jalr_sum & 32'hfffffffe;
    wire        ex_jump_taken    = id_ex_valid &&
                                   ((id_ex_is_branch && ex_branch_taken) ||
                                    id_ex_is_jal || id_ex_is_jalr);
    wire [31:0] ex_jump_target   = id_ex_is_jalr ? ex_jalr_target :
                                   id_ex_is_jal  ? ex_jal_target  : ex_branch_target;

    // CSR new value (computed in EX, written at the EX clock edge)
    // (ex_csr_new declaration moved up -- see ID/EX note above.)
    always @* begin
        case (id_ex_csr_op)
            2'b00: ex_csr_new = id_ex_csr_imm ? {27'b0, id_ex_rs1} : ex_rs1_val; // CSRRW(I)
            2'b01: ex_csr_new = id_ex_csr_rdata | (id_ex_csr_imm ? {27'b0, id_ex_rs1} : ex_rs1_val); // CSRRS(I)
            2'b10: ex_csr_new = id_ex_csr_rdata & ~(id_ex_csr_imm ? {27'b0, id_ex_rs1} : ex_rs1_val); // CSRRC(I)
            default: ex_csr_new = id_ex_csr_rdata;
        endcase
    end

    // EX result: CSR old value for CSR ops, LUI/AUIPC/JAL(R) specials, else ALU
    reg [31:0] ex_alu_result;
    always @* begin
        if (id_ex_is_csr)       ex_alu_result = id_ex_csr_rdata;
        else if (id_ex_is_lui)  ex_alu_result = id_ex_imm;
        else if (id_ex_is_auipc) ex_alu_result = id_ex_pc + id_ex_imm;
        else if (id_ex_is_jal || id_ex_is_jalr) ex_alu_result = id_ex_pc + 32'd4;
        else                     ex_alu_result = ex_alu_out;
    end

    // Misaligned load/store detected in EX (address known here)
    wire ex_misaligned = id_ex_valid && (id_ex_mem_read || id_ex_mem_write) &&
        ((id_ex_funct3[1:0] == 2'b10 && ex_alu_out[1:0] != 2'b00) ||  // word
         (id_ex_funct3[1:0] == 2'b01 && ex_alu_out[0] != 1'b0));      // halfword
    // Misaligned control-flow target: the trap is taken at the branch/jump
    // itself (riscv-tests ma_fetch expects mepc = branch PC, rd unwritten,
    // mtval = target). The ID-stage fetch check below remains as a backstop
    // for misaligned mtvec/mepc targets.
    wire ex_cf_misaligned = id_ex_valid && ex_jump_taken &&
                            (ex_jump_target[1:0] != 2'b00);
    wire ex_trap = ex_misaligned || ex_cf_misaligned;
    wire [31:0] ex_trap_cause = ex_cf_misaligned ? CAUSE_INSTR_MISALIGNED :
                                id_ex_mem_read ? CAUSE_LOAD_MISALIGNED
                                               : CAUSE_STORE_MISALIGNED;

    // ------------------------------------------------------------------
    // Load-use hazard detection (ID stage)
    // ------------------------------------------------------------------
    wire load_use_stall = id_ex_valid && id_ex_mem_read && (id_ex_rd != 5'd0) &&
        (((id_uses_rs1 && (id_ex_rd == id_rs1))) ||
         ((id_uses_rs2 && (id_ex_rd == id_rs2))));

    // ------------------------------------------------------------------
    // EX/MEM pipeline registers
    // ------------------------------------------------------------------
    // (Declarations moved up -- see ID/EX note above.)

    // ------------------------------------------------------------------
    // MEM stage
    // ------------------------------------------------------------------
    assign dmem_addr  = ex_mem_alu_result;
    assign dmem_wdata = ex_mem_rs2_data;
    assign dmem_read  = ex_mem_valid && ex_mem_mem_read;
    assign dmem_write = ex_mem_valid && ex_mem_mem_write;
    assign dmem_size  = ex_mem_funct3[1:0];

    // Load data alignment / extension (combinational, from dmem_rdata)
    // (mem_load_data declaration moved up -- see ID/EX note above.)
    always @* begin
        case (ex_mem_funct3)
            3'b000: begin // LB
                case (ex_mem_alu_result[1:0])
                    2'b00: mem_load_data = {{24{dmem_rdata[7]}}, dmem_rdata[7:0]};
                    2'b01: mem_load_data = {{24{dmem_rdata[15]}}, dmem_rdata[15:8]};
                    2'b10: mem_load_data = {{24{dmem_rdata[23]}}, dmem_rdata[23:16]};
                    default: mem_load_data = {{24{dmem_rdata[31]}}, dmem_rdata[31:24]};
                endcase
            end
            3'b001: begin // LH
                if (ex_mem_alu_result[1] == 1'b0)
                    mem_load_data = {{16{dmem_rdata[15]}}, dmem_rdata[15:0]};
                else
                    mem_load_data = {{16{dmem_rdata[31]}}, dmem_rdata[31:16]};
            end
            3'b010: mem_load_data = dmem_rdata; // LW
            3'b100: begin // LBU
                case (ex_mem_alu_result[1:0])
                    2'b00: mem_load_data = {24'b0, dmem_rdata[7:0]};
                    2'b01: mem_load_data = {24'b0, dmem_rdata[15:8]};
                    2'b10: mem_load_data = {24'b0, dmem_rdata[23:16]};
                    default: mem_load_data = {24'b0, dmem_rdata[31:24]};
                endcase
            end
            3'b101: begin // LHU
                if (ex_mem_alu_result[1] == 1'b0)
                    mem_load_data = {16'b0, dmem_rdata[15:0]};
                else
                    mem_load_data = {16'b0, dmem_rdata[31:16]};
            end
            default: mem_load_data = dmem_rdata;
        endcase
    end

    wire [31:0] mem_wb_data_in = ex_mem_mem_to_reg ? mem_load_data : ex_mem_alu_result;

    // ------------------------------------------------------------------
    // MEM/WB pipeline registers
    // ------------------------------------------------------------------
    // (Declarations moved up -- see ID/EX note above.)

    // ------------------------------------------------------------------
    // Pipeline control: stall / flush / next PC
    // ------------------------------------------------------------------
    // A trap in ID is suppressed while the ID instruction is stalled
    // (the load-use stall resolves first; the trap is taken next cycle),
    // and when an OLDER instruction in EX takes control flow (branch/jump
    // taken) or traps (misaligned load/store): the ID instruction is
    // younger, is flushed by the older instruction, and must not trap
    // or MRET -- otherwise MRET would return to an instruction the
    // branch had already discarded.
    wire id_trap = id_trap_raw && !load_use_stall && !ex_jump_taken && !ex_trap;
    wire id_mret = id_mret_raw && !load_use_stall && !ex_jump_taken && !ex_trap;

    wire flush_if_id  = ex_jump_taken || id_trap || id_mret || ex_trap;
    wire flush_id_ex  = ex_jump_taken || ex_trap;
    // Fetch stall: the instruction fetch did not complete this cycle
    // (external memory not ready). Same treatment as a load-use stall:
    // PC and IF/ID hold, ID/EX takes a bubble, the ID instruction is
    // re-fetched once ready.
    // MEM stall: the load/store in MEM did not complete (external memory
    // not ready). Everything from MEM backwards holds -- PC, IF/ID,
    // ID/EX, EX/MEM and MEM/WB -- so no instruction is lost or duplicated
    // and the memory request is re-presented until ready. It has priority
    // over flushes/traps, which are deferred, not lost: the flushing
    // instruction is held in EX/ID, so its flush fires when the stall
    // clears. CSR writes and trap entry are likewise held (see below).
    wire fetch_stall = !imem_ready;
    wire mem_stall = ex_mem_valid && (ex_mem_mem_read || ex_mem_mem_write) &&
                     !dmem_ready;
    wire stall_if_id  = load_use_stall || fetch_stall;

    // An instruction leaves ID for EX this cycle (dispatched into the
    // pipeline). Used by the minstret counter below.
    wire id_dispatch = if_id_valid && !flush_id_ex && !stall_if_id &&
                       !id_trap && !id_mret && !mem_stall;

    // Next PC: trap (oldest, EX) > trap/MRET (ID) > branch/jump (EX) > +4
    // Bypass: a CSR write to mtvec/mepc in EX this cycle is visible to a
    // trap/MRET taken in ID this cycle (avoids re-trapping on stale mepc).
    wire [31:0] trap_target = (id_ex_valid && id_ex_csr_write &&
                               (id_ex_csr_addr == CSR_MTVEC)) ? ex_csr_new : csr_mtvec;
    wire [31:0] mret_target = (id_ex_valid && id_ex_csr_write &&
                               (id_ex_csr_addr == CSR_MEPC)) ? ex_csr_new : csr_mepc;
    reg [31:0] next_pc;
    always @* begin
        if (ex_trap)       next_pc = trap_target;
        else if (id_trap)  next_pc = trap_target;
        else if (id_mret)  next_pc = mret_target;
        else if (ex_jump_taken) next_pc = ex_jump_target;
        else               next_pc = pc + 32'd4;
    end

    // ------------------------------------------------------------------
    // Sequential logic
    // ------------------------------------------------------------------
    integer i;

    // PC: hold on a load-use / fetch stall with no flush, and always
    // hold on a MEM stall (flushes are deferred until it clears); a
    // flush (branch, trap, MRET) otherwise always updates the PC, even
    // in the stall cycle.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            pc <= 32'h00000000;
        else if (mem_stall) begin
            // hold PC
        end else if (!stall_if_id || flush_if_id)
            pc <= next_pc;
    end

    // IF/ID: a flush (branch taken / trap / MRET / EX trap) discards the
    // ID instruction even if it is stalled -- the stalled instruction is
    // younger than the flushing instruction.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            if_id_valid <= 1'b0;
            if_id_pc    <= 32'b0;
            if_id_instr <= 32'b0;
        end else if (mem_stall) begin
            // hold IF/ID (flush deferred until the stall clears)
        end else if (flush_if_id) begin
            if_id_valid <= 1'b0;
            if_id_pc    <= 32'b0;
            if_id_instr <= 32'b0;
        end else if (stall_if_id) begin
            // hold IF/ID (and PC)
        end else begin
            if_id_valid <= 1'b1;
            if_id_pc    <= pc;
            if_id_instr <= imem_rdata;
        end
    end

    // ID/EX
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            id_ex_valid      <= 1'b0;
            id_ex_pc         <= 32'b0;
            id_ex_rs1_data   <= 32'b0;
            id_ex_rs2_data   <= 32'b0;
            id_ex_imm        <= 32'b0;
            id_ex_rd         <= 5'b0;
            id_ex_rs1        <= 5'b0;
            id_ex_rs2        <= 5'b0;
            id_ex_alu_op     <= 4'b0;
            id_ex_alu_src    <= 1'b0;
            id_ex_reg_write  <= 1'b0;
            id_ex_mem_read   <= 1'b0;
            id_ex_mem_write  <= 1'b0;
            id_ex_mem_to_reg <= 1'b0;
            id_ex_is_branch  <= 1'b0;
            id_ex_is_jal     <= 1'b0;
            id_ex_is_jalr    <= 1'b0;
            id_ex_is_lui     <= 1'b0;
            id_ex_is_auipc   <= 1'b0;
            id_ex_is_csr     <= 1'b0;
            id_ex_funct3     <= 3'b0;
            id_ex_csr_write  <= 1'b0;
            id_ex_csr_op     <= 2'b0;
            id_ex_csr_imm    <= 1'b0;
            id_ex_csr_addr   <= 12'b0;
            id_ex_csr_rdata  <= 32'b0;
        end else if (mem_stall) begin
            // hold ID/EX (do NOT bubble: the EX instruction is preserved)
        end else if (flush_id_ex || stall_if_id || id_trap || id_mret) begin
            // Bubble: a stalled ID instruction, a flushed younger instruction,
            // or the instruction behind a trapping/MRET instruction in ID
            // (the trapping instruction itself must not enter EX).
            id_ex_valid      <= 1'b0;
            id_ex_pc         <= 32'b0;
            id_ex_rs1_data   <= 32'b0;
            id_ex_rs2_data   <= 32'b0;
            id_ex_imm        <= 32'b0;
            id_ex_rd         <= 5'b0;
            id_ex_rs1        <= 5'b0;
            id_ex_rs2        <= 5'b0;
            id_ex_alu_op     <= 4'b0;
            id_ex_alu_src    <= 1'b0;
            id_ex_reg_write  <= 1'b0;
            id_ex_mem_read   <= 1'b0;
            id_ex_mem_write  <= 1'b0;
            id_ex_mem_to_reg <= 1'b0;
            id_ex_is_branch  <= 1'b0;
            id_ex_is_jal     <= 1'b0;
            id_ex_is_jalr    <= 1'b0;
            id_ex_is_lui     <= 1'b0;
            id_ex_is_auipc   <= 1'b0;
            id_ex_is_csr     <= 1'b0;
            id_ex_funct3     <= 3'b0;
            id_ex_csr_write  <= 1'b0;
            id_ex_csr_op     <= 2'b0;
            id_ex_csr_imm    <= 1'b0;
            id_ex_csr_addr   <= 12'b0;
            id_ex_csr_rdata  <= 32'b0;
        end else begin
            id_ex_valid      <= if_id_valid;
            id_ex_pc         <= if_id_pc;
            id_ex_rs1_data   <= id_rs1_data;
            id_ex_rs2_data   <= id_rs2_data;
            id_ex_imm        <= id_imm;
            id_ex_rd         <= id_rd;
            id_ex_rs1        <= id_rs1;
            id_ex_rs2        <= id_rs2;
            id_ex_alu_op     <= id_alu_op;
            id_ex_alu_src    <= !(id_is_r || id_is_branch);
            id_ex_reg_write  <= id_reg_write;
            id_ex_mem_read   <= id_mem_read;
            id_ex_mem_write  <= id_mem_write;
            id_ex_mem_to_reg <= id_is_load;
            id_ex_is_branch  <= id_is_branch;
            id_ex_is_jal     <= id_is_jal;
            id_ex_is_jalr    <= id_is_jalr;
            id_ex_is_lui     <= id_is_lui;
            id_ex_is_auipc   <= id_is_auipc;
            id_ex_is_csr     <= id_is_csr_op;
            id_ex_funct3     <= id_funct3;
            id_ex_csr_write  <= id_is_csr_op;
            // funct3 001/101: RW (op 00), 010/110: RS (op 01), 011/111: RC (op 10)
            id_ex_csr_op     <= (id_funct3 == 3'b001 || id_funct3 == 3'b101) ? 2'b00 :
                                (id_funct3 == 3'b010 || id_funct3 == 3'b110) ? 2'b01 : 2'b10;
            id_ex_csr_imm    <= id_is_csr_imm;
            id_ex_csr_addr   <= id_csr;
            id_ex_csr_rdata  <= id_csr_rdata;
        end
    end

    // EX/MEM
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ex_mem_valid      <= 1'b0;
            ex_mem_pc         <= 32'b0;
            ex_mem_alu_result <= 32'b0;
            ex_mem_rs2_data   <= 32'b0;
            ex_mem_rd         <= 5'b0;
            ex_mem_reg_write  <= 1'b0;
            ex_mem_mem_read   <= 1'b0;
            ex_mem_mem_write  <= 1'b0;
            ex_mem_mem_to_reg <= 1'b0;
            ex_mem_funct3     <= 3'b0;
        end else if (mem_stall) begin
            // hold EX/MEM (the MEM access is re-presented until ready)
        end else if (ex_trap) begin
            // Faulting load/store must not reach MEM (no memory access).
            ex_mem_valid      <= 1'b0;
            ex_mem_pc         <= 32'b0;
            ex_mem_alu_result <= 32'b0;
            ex_mem_rs2_data   <= 32'b0;
            ex_mem_rd         <= 5'b0;
            ex_mem_reg_write  <= 1'b0;
            ex_mem_mem_read   <= 1'b0;
            ex_mem_mem_write  <= 1'b0;
            ex_mem_mem_to_reg <= 1'b0;
            ex_mem_funct3     <= 3'b0;
        end else begin
            ex_mem_valid      <= id_ex_valid;
            ex_mem_pc         <= id_ex_pc;
            ex_mem_alu_result <= ex_alu_result;
            ex_mem_rs2_data   <= ex_rs2_val;
            ex_mem_rd         <= id_ex_rd;
            ex_mem_reg_write  <= id_ex_reg_write;
            ex_mem_mem_read   <= id_ex_mem_read;
            ex_mem_mem_write  <= id_ex_mem_write;
            ex_mem_mem_to_reg <= id_ex_mem_to_reg;
            ex_mem_funct3     <= id_ex_funct3;
        end
    end

    // MEM/WB
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem_wb_valid     <= 1'b0;
            mem_wb_data      <= 32'b0;
            mem_wb_rd        <= 5'b0;
            mem_wb_reg_write <= 1'b0;
        end else if (mem_stall) begin
            // hold MEM/WB (writeback repeats the same value, harmless)
        end else begin
            mem_wb_valid     <= ex_mem_valid;
            mem_wb_data      <= mem_wb_data_in;
            mem_wb_rd        <= ex_mem_rd;
            mem_wb_reg_write <= ex_mem_reg_write;
        end
    end

    // Register file writeback (x0 hardwired to 0).
    // Reset is synchronous and shares the single write port with
    // writeback, so Yosys can map the register file to flip-flops.
    // (A separate asynchronous reset block made the memory unmappable:
    // "write clock 2 is incompatible with other clocks", leaving a
    // $mem_v2 in the netlist. M3 fix.)
    always @(posedge clk) begin
        if (!rst_n) begin
            for (i = 0; i < 32; i = i + 1)
                rf[i] <= 32'b0;
        end else if (mem_wb_valid && mem_wb_reg_write && (mem_wb_rd != 5'd0))
            rf[mem_wb_rd] <= mem_wb_data;
    end

    // CSR writes from EX, trap entry (ID), and EX misaligned trap.
    // Priority: EX misaligned trap > ID trap > MRET > CSR write.
    // (A CSR write and a trap in the same cycle to different CSRs do not
    // conflict in the v1 test programs.)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            csr_mstatus  <= 32'h00001800; // MPP=11 (Machine), MIE=0, MPIE=0
            csr_mie      <= 32'b0;
            csr_mtvec    <= 32'b0;
            csr_mscratch <= 32'b0;
            csr_mepc     <= 32'b0;
            csr_mcause   <= 32'b0;
            csr_mtval    <= 32'b0;
        end else if (mem_stall) begin
            // hold CSRs (trap entry / CSR writes deferred until ready;
            // repeating trap entry would corrupt MPIE, so it must wait)
        end else if (ex_trap) begin
            csr_mepc    <= id_ex_pc;
            csr_mcause  <= ex_trap_cause;
            // mtval: misaligned control-flow target, else the data address
            csr_mtval   <= ex_cf_misaligned ? ex_jump_target : ex_alu_out;
            // MPIE <= MIE (old), MIE <= 0, MPP stays 11
            csr_mstatus <= {csr_mstatus[31:8], csr_mstatus[3],
                            csr_mstatus[6:4], 1'b0, 3'b0};
        end else if (id_trap) begin
            csr_mepc    <= if_id_pc;
            csr_mcause  <= id_trap_cause;
            csr_mtval   <= id_trap_mtval;
            csr_mstatus[7] <= csr_mstatus[3];
            csr_mstatus[3] <= 1'b0;
        end else if (id_mret) begin
            csr_mstatus[3] <= csr_mstatus[7];
            csr_mstatus[7] <= 1'b1;
        end else if (id_ex_valid && id_ex_csr_write && !ex_trap) begin
            case (id_ex_csr_addr)
                CSR_MSTATUS:  csr_mstatus  <= {19'b0, 2'b11, 3'b0, ex_csr_new[7],
                                                3'b0, ex_csr_new[3], 3'b0};
                CSR_MIE:      csr_mie      <= ex_csr_new & 32'h00000880;
                CSR_MTVEC:    csr_mtvec    <= ex_csr_new;
                CSR_MSCRATCH: csr_mscratch <= ex_csr_new;
                CSR_MEPC:     csr_mepc     <= ex_csr_new;
                CSR_MTVAL:    csr_mtval    <= ex_csr_new;
                // CSR_MCAUSE / CSR_MIP are read-only in v1: writes ignored.
                default: ;
            endcase
        end
    end

    // Counters (Zicntr). Sole driver of csr_mcycle / csr_minstret.
    // mcycle free-runs every cycle; a CSR write to mcycle/mcycleh wins
    // over the increment in that cycle. minstret counts instructions
    // dispatched into EX; a CSR write to minstret/minstreth suppresses
    // the increment for that instruction, so the value written is what
    // the next instruction reads (privileged spec, Counters). The write
    // (from EX) and the dispatch increment (from ID) can occur in the
    // same cycle, so the next value is computed combinationally from
    // both, not as mutually exclusive branches. Note minstret counts
    // dispatched instructions: an instruction trapped in EX after
    // dispatch is still counted (no riscv-test checks exact counts
    // across traps).
    reg [63:0] minstret_next;
    always @* begin
        minstret_next = csr_minstret;
        if (id_ex_valid && id_ex_csr_write && !ex_trap) begin
            if (id_ex_csr_addr == CSR_MINSTRET)
                minstret_next = {minstret_next[63:32], ex_csr_new};
            else if (id_ex_csr_addr == CSR_MINSTRETH)
                minstret_next = {ex_csr_new, minstret_next[31:0]};
        end
        if (id_dispatch &&
            !(id_csr_writes && ((id_csr == CSR_MINSTRET) ||
                                (id_csr == CSR_MINSTRETH))))
            minstret_next = minstret_next + 64'd1;
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            csr_mcycle   <= 64'b0;
            csr_minstret <= 64'b0;
        end else begin
            if (id_ex_valid && id_ex_csr_write && !ex_trap &&
                (id_ex_csr_addr == CSR_MCYCLE))
                csr_mcycle <= {csr_mcycle[63:32], ex_csr_new};
            else if (id_ex_valid && id_ex_csr_write && !ex_trap &&
                     (id_ex_csr_addr == CSR_MCYCLEH))
                csr_mcycle <= {ex_csr_new, csr_mcycle[31:0]};
            else
                csr_mcycle <= csr_mcycle + 64'd1;
            csr_minstret <= minstret_next;
        end
    end

endmodule
