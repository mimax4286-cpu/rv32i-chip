#!/bin/bash
# 06_magic.sh -- Magic をソースからビルドして入れる
#
# ローカルVMの Magic 8.3.105 (Ubuntu パッケージ) は現行 sky130A.tech
# を読めない (要 >= 8.3.693) ため、ローカルでは Magic 系ステップと
# Netgen.LVS をスキップしてきた。Colab では PDK 互換の Magic を
# 公式ソース (RTimothyEdwards/magic) のタグ 8.3.709 からビルドする。
# これが入ればフローはスキップなし (ケースA) で実行できる。
# ビルド所要は目安 5-15 分 (Colab の 2 vCPU 前提、あくまで推定)。
set -e

TAG="8.3.709"

if [ -x /usr/local/bin/magic ]; then
    echo "magic は既に /usr/local/bin/magic にあります。ビルドを省略します。"
    echo "quit" | timeout 30 /usr/local/bin/magic -dnull -noconsole 2>&1 | head -3 || true
    exit 0
fi

cd /tmp
curl -fL -o "magic-${TAG}.tar.gz" \
    "https://github.com/RTimothyEdwards/magic/archive/refs/tags/${TAG}.tar.gz"
tar xzf "magic-${TAG}.tar.gz"
cd "magic-${TAG}"

./configure
make -j"$(nproc)"
make install

echo "--- installed ---"
echo "quit" | timeout 30 magic -dnull -noconsole 2>&1 | head -3 || true
echo "06_magic: OK"
