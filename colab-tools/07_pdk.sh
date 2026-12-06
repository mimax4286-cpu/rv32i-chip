#!/bin/bash
# 07_pdk.sh -- Sky130 PDK を Ciel で取得し有効化する
#
# ローカルVMの ~/.ciel と同じ open_pdks バージョン
#   2fdf40d5736413bb321c31418462aefc17b919b8
# を使う (ciel のリモート manifest に存在することを確認済み)。
#
# GitHub Actions 版の変更点:
#   - PDK ルートは環境変数 PDK_ROOT を優先する。ワークフローは
#     $GITHUB_WORKSPACE/.ciel を渡し、actions/cache の対象にする
#     (未指定なら従来どおり $HOME/.ciel)。
#     config.yaml 内の PDK パスはワークフローがこのルートへ
#     書き換える (config_colab.yaml 生成)。
#   - ciel は .venv-gha の中にあるため、あれば先に有効化する。
#   - キャッシュ復元後に ciel fetch/enable が即時完了するかは
#     未検証 (設計書 §8)。だめでも fetch し直すだけで上限内。
set -e
cd "$(dirname "$0")/.."

if [ -f .venv-gha/bin/activate ]; then
    # shellcheck disable=SC1091
    . .venv-gha/bin/activate
fi

PDK_VERSION="2fdf40d5736413bb321c31418462aefc17b919b8"
export PDK_ROOT="${PDK_ROOT:-$HOME/.ciel}"

ciel fetch --pdk-family sky130 --pdk-root "$PDK_ROOT" "$PDK_VERSION"
ciel enable --pdk-family sky130 --pdk-root "$PDK_ROOT" "$PDK_VERSION"

echo "--- config.yaml が必要とする PDK ファイルの存在確認 ---"
REQUIRED="
sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__ff_n40C_1v95.lib
sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__ss_100C_1v60.lib
sky130A/libs.ref/sky130_sram_macros/gds/sky130_sram_2kbyte_1rw1r_32x512_8.gds
sky130A/libs.ref/sky130_sram_macros/lef/sky130_sram_2kbyte_1rw1r_32x512_8.lef
sky130A/libs.ref/sky130_sram_macros/lib/sky130_sram_2kbyte_1rw1r_32x512_8_TT_1p8V_25C.lib
sky130A/libs.tech/librelane/config.tcl
sky130A/libs.tech/magic/sky130A.magicrc
"
MISSING=0
for f in $REQUIRED; do
    if [ -f "$PDK_ROOT/$f" ]; then
        echo "  OK      $f"
    else
        echo "  MISSING $f"
        MISSING=1
    fi
done
if [ "$MISSING" -ne 0 ]; then
    echo "ERROR: 不足ファイルがあります。ライブラリ一式を含めて入れ直してください:" >&2
    echo "  ciel enable --pdk-family sky130 --pdk-root \"\$HOME/.ciel\" -l all $PDK_VERSION" >&2
    exit 1
fi
echo "07_pdk: OK"
