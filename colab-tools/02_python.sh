#!/bin/bash
# 02_python.sh -- Python パッケージをローカルVMと同じ版数で入れる
#
# GitHub Actions 版: システム Python ではなく、リポジトリ直下の venv
# (.venv-gha) に入れる。venv をワークスペース内に置くことで
# actions/cache の対象にでき、2回目以降のセットアップを短縮する
# (設計書 github-actions-design.md §3/§6)。キャッシュから復元された
# 場合は venv が既にあるので作成を省略し、pip install は充足確認
# としてそのまま実行する。
#
# ローカルVMの .venv-librelane 実績:
#   librelane 3.0.17 / ciel 2.6.1 / pyosys 0.71.post40 / klayout(pip) 0.30.14
# pyosys は Yosys 0.71 の libyosys を Python モジュールとして提供する
# (yosys 本体 CLI は同梱されないため、別途 05_yosys_shim.sh で shim を置く)。
set -e
cd "$(dirname "$0")/.."

VENV_DIR=".venv-gha"
if [ ! -x "$VENV_DIR/bin/python" ]; then
    python3 -m venv "$VENV_DIR"
fi
# shellcheck disable=SC1091
. "$VENV_DIR/bin/activate"

pip install --no-cache-dir \
    "librelane==3.0.17" \
    "ciel==2.6.1" \
    "pyosys==0.71.post40" \
    "klayout==0.30.14"

python3 - <<'EOF'
import importlib.metadata as md
for pkg in ("librelane", "ciel", "pyosys", "klayout"):
    print(f"{pkg} == {md.version(pkg)}")
from pyosys import libyosys  # noqa: F401
print("pyosys libyosys import: OK")
EOF

echo "02_python: OK"
