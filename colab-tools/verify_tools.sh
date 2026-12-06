#!/bin/bash
# verify_tools.sh -- 全ツールの版数を表示し、Magic の PDK 互換性を判定する
#
# 判定結果でフローの実行方法が決まる:
#   ケースA: Magic が sky130A.tech を読める (>= 8.3.693 かつ tech
#            ロード成功) -> フローをスキップなしで実行できる
#   ケースB: それ以外 -> ローカルVMと同じスキップ指定で実行する
# このスクリプトは読み取り専用 (何も変更しない)。
#
# GitHub Actions 版の変更点: PDK_ROOT は環境変数を優先し、.venv-gha
# があれば有効化する。現在のワークフローは設計どおりケースB固定で
# 実行するため、この判定はログに残すためのもの (想定はケースB)。
cd "$(dirname "$0")/.."
export PATH="$(pwd)/colab-bin:$PATH"
export PDK_ROOT="${PDK_ROOT:-$HOME/.ciel}"

if [ -f .venv-gha/bin/activate ]; then
    # shellcheck disable=SC1091
    . .venv-gha/bin/activate
fi

echo "===== 環境 ====="
lsb_release -d 2>/dev/null || cat /etc/os-release | head -2
python3 --version
echo "nproc: $(nproc)"
df -h . 2>/dev/null | tail -1

echo "===== Python パッケージ ====="
python3 - <<'EOF'
import importlib.metadata as md
for pkg in ("librelane", "ciel", "pyosys", "klayout"):
    try:
        print(f"{pkg} == {md.version(pkg)}")
    except md.PackageNotFoundError:
        print(f"{pkg} == (not installed)")
EOF

echo "===== バイナリ ====="
echo "-- yosys (shim 経由, フローが使う実体は pyosys/libyosys 0.71)"
colab-bin/yosys -V || true
echo "-- openroad"
timeout 20 openroad -version </dev/null || true
echo "-- sta"
timeout 20 sta -version </dev/null || true
echo "-- klayout (colab-bin 経由 = .deb 版 0.28.x)"
timeout 20 klayout -v </dev/null || true
echo "-- netgen"
echo "quit" | timeout 30 netgen -batch 2>/dev/null | head -1 || true
echo "-- verilator"
verilator --version 2>/dev/null || true

echo "===== Magic 互換性判定 ====="
MAGIC_OK=0
MAGIC_VER=""
if command -v magic >/dev/null 2>&1; then
    BANNER="$(echo "quit" | timeout 30 magic -dnull -noconsole 2>&1 || true)"
    echo "$BANNER" | head -3
    MAGIC_VER="$(echo "$BANNER" | grep -oE '8\.3\.[0-9]+' | head -1)"
    echo "magic version: ${MAGIC_VER:-unknown}"
    MAGICRC="$PDK_ROOT/sky130A/libs.tech/magic/sky130A.magicrc"
    if [ -n "$MAGIC_VER" ] && [ -f "$MAGICRC" ]; then
        MINOR="${MAGIC_VER##*.}"
        LOAD_OUT="$(echo "quit" | timeout 60 magic -dnull -noconsole -rcfile "$MAGICRC" 2>&1)"
        LOAD_RC=$?
        echo "$LOAD_OUT" | tail -3
        if [ "$MINOR" -ge 693 ] && [ "$LOAD_RC" -eq 0 ] \
           && ! echo "$LOAD_OUT" | grep -qiE "error|cannot|failed"; then
            MAGIC_OK=1
        fi
    fi
else
    echo "magic が見つかりません"
fi

echo "===================="
if [ "$MAGIC_OK" -eq 1 ]; then
    echo "判定: ケースA -- Magic 互換性 OK (バージョン ${MAGIC_VER})"
    echo "(現在のワークフローはケースB固定。ケースAで回す場合は YAML のスキップ指定を見直すこと)"
else
    echo "判定: ケースB -- Magic が使えないか互換性を確認できませんでした"
    echo "ワークフローはケースB (ローカルと同じスキップ) で実行されます。"
fi
