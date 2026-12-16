# chip/pad_cfg.tcl -- RV32I chip pad-ring configuration (from TD4 precedent)
# Copy of LibreLane 3.0.17's default scripts/openroad/common/
# pad_cfg.tcl with one addition: align_ring_to_core_edge, called
# at the very end (connect_by_abutment re-snaps some pads to the
# row sites and would undo an earlier alignment).
# the ef_io ring cells so their core-side edges (the ring bus
# datum) coincide. See the proc comment below. Everything else is
# the stock LibreLane file.
#
# Copyright 2025 LibreLane Contributors
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

source $::env(SCRIPTS_DIR)/openroad/common/set_global_connections.tcl
set_global_connections

puts "\[INFO\] Generating padring…"

set block [ord::get_db_block]
set units [$block getDefUnits]

# Pad Placement Algorithm
#
# For all sides:
#
# 1. Sum up all pad widths for the side
# 2. If that value is larger than the side, throw an error
# 3. Subtract that value from the side width
# 4. Divide this value with the number of pads for this side + 1
# 5. Round this value to the minimum site width (this is the spacing between pads)
# 6. Multiply this value with the number of pads for this side minus one, subtract this value from the side width
# 7. Divide this value by two, this is the spacing from pads to corners
# 8. Throw an error if this spacing is not a multiple of the minimum site width

set DIE_HEIGHT [expr {[lindex $::env(DIE_AREA) 3] - [lindex $::env(DIE_AREA) 1]}]
set DIE_WIDTH [expr {[lindex $::env(DIE_AREA) 2] - [lindex $::env(DIE_AREA) 0]}]

# Get pad and corner site
set pad_site [pad::find_site $::env(PAD_SITE_NAME)]
set pad_corner_site [pad::find_site $::env(PAD_CORNER_SITE_NAME)]

if { $pad_site == "NULL" } {
    puts stderr "\[ERROR\] No pad site $::env(PAD_SITE_NAME) found."
    exit 1
}

if { $pad_corner_site == "NULL" } {
    puts stderr "\[ERROR\] No pad corner site $::env(PAD_CORNER_SITE_NAME) found."
    exit 1
}

if { [$pad_site getClass] != "PAD" } {
    puts stderr "\[ERROR\] Wrong class for pad site $::env(PAD_SITE_NAME): [$pad_site getClass] (expected PAD)."
    exit 1
}

if { [$pad_corner_site getClass] != "PAD" } {
    puts stderr "\[ERROR\] Wrong class for pad corner site $::env(PAD_CORNER_SITE_NAME): [$pad_corner_site getClass] (expected PAD)."
    exit 1
}

set pad_site_width [expr double([$pad_site getWidth]) / $units]
set pad_site_height [expr double([$pad_site getHeight]) / $units]

set pad_corner_site_width [expr double([$pad_corner_site getWidth]) / $units]
set pad_corner_site_height [expr double([$pad_corner_site getHeight]) / $units]

puts "\[INFO\] $::env(PAD_SITE_NAME): $pad_site_width μm by $pad_site_height μm"
puts "\[INFO\] $::env(PAD_CORNER_SITE_NAME): $pad_corner_site_width μm by $pad_corner_site_height μm"

# Make IO sites
make_io_sites \
    -horizontal_site $::env(PAD_SITE_NAME) \
    -vertical_site $::env(PAD_SITE_NAME) \
    -corner_site $::env(PAD_CORNER_SITE_NAME) \
    -offset $::env(PAD_EDGE_SPACING)

set sides {PAD_SOUTH PAD_EAST PAD_NORTH PAD_WEST}
set vertical_sides [list PAD_EAST PAD_WEST]
set horizontal_sides [list PAD_SOUTH PAD_NORTH]
set row_names [dict create PAD_SOUTH IO_SOUTH PAD_EAST IO_EAST PAD_NORTH IO_NORTH PAD_WEST IO_WEST]

foreach side $sides {
    puts "Placing pads for $side…"
    set sum_of_cell_widths 0
    
    foreach inst_name $::env($side) {
        if { [set inst [$block findInst $inst_name]] == "NULL" } {
            puts stderr "\[ERROR\] No instance $inst_name found."
            exit 1
        }
        set master_name [[$inst getMaster] getName]
        
        # Convert to micrometer
        set width  [expr [[$inst getMaster] getWidth] / $units]
        set height [expr [[$inst getMaster] getHeight] / $units]
        
        puts "$master_name: $width $height"
        incr sum_of_cell_widths $width
    }

    puts "The sum of cell widths for $side: $sum_of_cell_widths"
    
    # Get the available space for the side
    set side_width 0
    if {[lsearch -exact $horizontal_sides $side] >= 0} {
        set horizontal_side_width [expr ($DIE_WIDTH - $::env(PAD_EDGE_SPACING) * 2 - $pad_corner_site_width * 2)]
        puts "horizontal_side_width: $horizontal_side_width"
        set side_width $horizontal_side_width
    }
    if {[lsearch -exact $vertical_sides $side] >= 0} {
        set vertical_side_width [expr ($DIE_HEIGHT - $::env(PAD_EDGE_SPACING) * 2 - $pad_corner_site_height * 2)]
        puts "vertical_side_width: $vertical_side_width"
        set side_width $vertical_side_width
    }
    
    if {$sum_of_cell_widths > $side_width} {
        puts "\[Error\] Sum of cell widths for $side is larger than the width of this side."
        exit 1
    }

    set space_for_fill [expr $side_width - $sum_of_cell_widths]
    puts "space_for_fill: $space_for_fill"

    set space_between_pads [expr $space_for_fill / ([llength $::env($side)] + 1)]
    puts "space_between_pads: $space_between_pads"
    
    # Round to minimum site width (min. filler)
    set space_between_pads_min_filler [expr round(floor($space_between_pads / $pad_site_width) * $pad_site_width * 1000) / 1000]
    puts "space_between_pads_min_filler: $space_between_pads_min_filler"

    # The spacing for the pads on the side (the remaining space)
    set space_side [expr round(($space_for_fill - $space_between_pads_min_filler * ([llength $::env($side)] - 1)) / 2 * 1000) / 1000]
    
    if { $space_side != round(floor($space_side / $pad_site_width) * $pad_site_width * 1000) / 1000 } {
        puts "\[Error\] The remaining area for the pads on the side ($space_side) is not divisible by the minimum site width (minimum filler: $pad_site_width)."
        exit 1
    }
    
    # Get the start position for each side
    set cur_pos 0.0
    if {[lsearch -exact $horizontal_sides $side] >= 0} {
        set cur_pos [expr $cur_pos + $space_side + $::env(PAD_EDGE_SPACING) + $pad_corner_site_width]
    }
    if {[lsearch -exact $vertical_sides $side] >= 0} {
        set cur_pos [expr $cur_pos + $space_side + $::env(PAD_EDGE_SPACING) + $pad_corner_site_height]
    }
    
    # For all instances
    foreach inst_name $::env($side) {
        if { [set inst [$block findInst $inst_name]] == "NULL" } {
            puts stderr "\[ERROR\] No instance $instance_name found."
            exit 1
        }
        set master_name [[$inst getMaster] getName]
        
        # Convert to micrometer
        set width  [expr [[$inst getMaster] getWidth] / $units]
        set height [expr [[$inst getMaster] getHeight] / $units]
        
        # Place the pads        
        place_pad -row [dict get $row_names $side] -location $cur_pos $inst_name -master $master_name
        
        # Increment current position
        set cur_pos [expr $cur_pos + $space_between_pads_min_filler + $width]
    }
}

puts "\[INFO\] Placing corner cells…"

# Place corner cells
place_corners $::env(PAD_CORNER)

puts "\[INFO\] Placing filler cells…"

# Place filler cells
place_io_fill -row IO_NORTH {*}$::env(PAD_FILLERS)
place_io_fill -row IO_SOUTH {*}$::env(PAD_FILLERS)
place_io_fill -row IO_WEST {*}$::env(PAD_FILLERS)
place_io_fill -row IO_EAST {*}$::env(PAD_FILLERS)


# --- TD4 addition: core-edge alignment of the ef_io ring ---------
# The ef_io ring bus datum is the core-side edge of the cells:
# GPIO pads are 210.965 um deep, power pads and bus slices are
# 197.965 um deep and the corner cell is 200 x 204 um, and their
# bus pin offsets only agree when measured from the core-side edge
# (e.g. AMUXBUS_A sits 143.895 um below the core-side edge in all
# three families). The default placement aligns every cell at the
# die edge instead, leaving the GPIO family's bus pins 13 um away
# from the slice/power family's, and connect_by_abutment then
# shorts AMUXBUS_B into VDDIO_Q (PAD-0002). The proc below forces
# every ring cell's core-side edge onto the GPIO pads' core-side
# edge (the datum) on its side: GPIO pads stay, power pads and
# slices move 13 um, corners move 10.965 um (x) / 6.965 um (y).
# It also repairs the east/north power pads, which place_pad
# anchors extending out of the die. Only a cell's depth axis
# (extent > 150 um) is ever shifted; along-side positions and the
# corner overlap this creates in plan view are the ef_io frame's
# own geometry (the corner's bus legs run under the first filler).
proc align_ring_to_core_edge {} {
    set block $::block
    set die [$block getDieArea]
    set dcx [expr {([$die xMin] + [$die xMax]) / 2}]
    set dcy [expr {([$die yMin] + [$die yMax]) / 2}]
    # Datum lines from the GPIO pads (place_pad anchors those
    # correctly on all four sides): the core-side edge per side.
    foreach {side var} {PAD_NORTH north PAD_SOUTH south PAD_EAST east PAD_WEST west} {
        foreach name $::env($side) {
            set inst [$block findInst $name]
            if { $inst eq "NULL" } { continue }
            if { [[$inst getMaster] getName] ne "sky130_ef_io__gpiov2_pad_wrapped" } { continue }
            set bb [$inst getBBox]
            switch $var {
                north { set datum(north) [$bb yMin] }
                south { set datum(south) [$bb yMax] }
                east  { set datum(east)  [$bb xMin] }
                west  { set datum(west)  [$bb xMax] }
            }
            break
        }
    }
    foreach inst [$block getInsts] {
        set mname [[$inst getMaster] getName]
        if { ![string match "sky130_ef_io__*" $mname] } { continue }
        set bb [$inst getBBox]
        set dx 0; set dy 0
        # An axis is the cell's depth axis when its extent on that
        # axis is a pad depth (> 150 um); the along-side axis
        # (<= 80 um) is never touched. Corners qualify on both.
        if { [$bb yMax] - [$bb yMin] > 150000 } {
            set cy [expr {([$bb yMin] + [$bb yMax]) / 2}]
            if { $cy < $dcy } { set dy [expr {$datum(south) - [$bb yMax]}] } \
            else             { set dy [expr {$datum(north) - [$bb yMin]}] }
        }
        if { [$bb xMax] - [$bb xMin] > 150000 } {
            set cx [expr {([$bb xMin] + [$bb xMax]) / 2}]
            if { $cx < $dcx } { set dx [expr {$datum(west) - [$bb xMax]}] } \
            else             { set dx [expr {$datum(east) - [$bb xMin]}] }
        }
        if { $dx != 0 || $dy != 0 } {
            # NB: setLocation positions the bounding box's lower
            # left, NOT the instance origin (for R90/MX cells the
            # origin is offset from the bbox by the cell depth).
            $inst setPlacementStatus PLACED
            $inst setLocation [expr {[$bb xMin] + $dx}] [expr {[$bb yMin] + $dy}]
            $inst setPlacementStatus FIRM
            puts "\[INFO\] align_ring: [$inst getName] shifted by ($dx, $dy) DBU"
        }
    }
}
# TD4: align before abutment too -- the abutment check itself
# fails (PAD-0002) on the unaligned geometry.
align_ring_to_core_edge

puts "\[INFO\] Connecting ring signals…"

# Connect the ring signals
connect_by_abutment

# Place bondpads (if needed)
if { [info exists ::env(PAD_BONDPAD_NAME)] } {
    puts "\[INFO\] Placing bondpads…"
    
    foreach side $sides {
        foreach inst_name $::env($side) {
            if { [set inst [$block findInst $inst_name]] == "NULL" } {
                puts stderr "\[ERROR\] No instance $inst_name found."
                exit 1
            }
            set master_name [[$inst getMaster] getName]

            dict for {master_regex offset} $::env(PAD_BONDPAD_OFFSETS) {
                set offset_x [lindex $offset 0]
                set offset_y [lindex $offset 1]
                
                if {[regexp $master_regex $master_name match]} {
                    puts "\[INFO\] Placing bondpad $::env(PAD_BONDPAD_NAME) for $inst_name of type $master_name at offset ($offset_x, $offset_y)…"
                    place_bondpad -bond $::env(PAD_BONDPAD_NAME) $inst_name -offset [list $offset_x $offset_y]
                }
            }
        }
    }
}

# Place io terminals (if needed)
if { [info exists ::env(PAD_PLACE_IO_TERMINALS)] } {
    puts "\[INFO\] Placing I/O terminals…"
    
    foreach side $sides {
        foreach inst_name $::env($side) {
            if { [set inst [$block findInst $inst_name]] == "NULL" } {
                puts stderr "\[ERROR\] No instance $inst_name found."
                exit 1
            }
            set master_name [[$inst getMaster] getName]
    
            # Try to find the master in PAD_PLACE_IO_TERMINALS
            foreach master_pin $::env(PAD_PLACE_IO_TERMINALS) {
            
                # Split the master name and the pin name
                set parts [split $master_pin /]
                set check_master_name [lindex $parts 0]
                set pin_name [lindex $parts 1]
                
                # Found a match, place the terminal
                if {$master_name == $check_master_name} {
                    place_io_terminals $inst_name/$pin_name
                    break
                }
            }
        }
    }
}

# Remove io rows to avoid causing confusion with the other tools
puts "\[INFO\] Removing I/O rows…"
remove_io_rows

# TD4: align last -- connect_by_abutment re-snaps the east/north
# power pads to the row sites, which puts them outside the die;
# the core-edge alignment has to be the final word on positions.
align_ring_to_core_edge
