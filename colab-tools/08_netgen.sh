#!/bin/bash
# 08_netgen.sh -- Netgen をソースからビルドして入れる (試行⑪)
#
# apt の netgen-lvs 1.5.133 は、pnl.v の名前付きピン接続にある
# 32要素 concatenation (.din0({net1809,...})) を読むと
# buffer overflow で abort する (ローカル再現済み、run #20/#21)。
# 現行 netgen 1.5.336 は同じ pnl.v をクラッシュなく読み切ることを
# ローカルで実証済み (2026-12-13、3.2秒)。
# ここでは検証済みコミットを固定してソースビルドし、
# 01_apt.sh が作った /usr/local/bin/netgen -> /usr/bin/netgen-lvs
# のシンボリックリンクを置き換える。
set -e

COMMIT="6135d490f385c41e82aa72f9828e94cc0147141f"

cd /tmp
curl -fL -o "netgen-${COMMIT}.tar.gz" \
    "https://github.com/RTimothyEdwards/netgen/archive/${COMMIT}.tar.gz"
tar xzf "netgen-${COMMIT}.tar.gz"
cd "netgen-${COMMIT}"

./configure
make -j"$(nproc)"

# シンボリックリンク越しに apt 版を上書きしないよう先に外す
rm -f /usr/local/bin/netgen
make install

echo "--- installed ---"
echo "quit" | timeout 30 netgen -batch 2>&1 | head -3 || true
ls -l /usr/local/bin/netgen
echo "08_netgen: OK"
