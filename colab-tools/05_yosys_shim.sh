#!/bin/bash
# 05_yosys_shim.sh -- yosys shim を colab-bin/ に配置する
#
# pyosys wheel には yosys コマンドが無いため、LibreLane が呼ぶ
# `yosys -y ...` を受ける shim (colab-tools/yosys-shim) を置く。
# ローカルVMの tools/bin/yosys と同じ仕組み。
# フロー実行時はワークフローが colab-bin/ を PATH 先頭に置く。
#
# GitHub Actions 版の変更点: shim のスモークテストは pyosys を
# import するため、.venv-gha があれば先に有効化する (Colab では
# システム Python に入っていたので不要だった)。
set -e
cd "$(dirname "$0")/.."
mkdir -p colab-bin

if [ -f .venv-gha/bin/activate ]; then
    # shellcheck disable=SC1091
    . .venv-gha/bin/activate
fi

cp colab-tools/yosys-shim colab-bin/yosys
chmod +x colab-bin/yosys

# スモークテスト: -y モードで Python スクリプトが実行できること
cat > /tmp/yosys_shim_test.py <<'EOF'
import sys
from pyosys import libyosys as ys
print("yosys shim smoke test: OK, argv =", sys.argv[1:])
EOF
colab-bin/yosys -y /tmp/yosys_shim_test.py -q -- hello
colab-bin/yosys -V
echo "05_yosys_shim: OK"
