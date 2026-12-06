#!/bin/bash
# 03_openroad.sh -- OpenROAD 公式プリビルト .deb を入れる
#
# ローカルVM実績と同一ビルド 26Q2-1164-g08f67ee5ec を、公式配布元
# OpenROAD VaultLink (Precision Innovations) から取得する。
# この .deb には OpenSTA の `sta` (3.1.0) も同梱されている
# (ローカルVMの restore_tools.sh の記述どおり)。
# VaultLink の API が返すファイル一覧と MD5 (base64) を確認済み:
#   22.04: md5 2dca4931775483eb0de8dbcfd2fbbcd8
#   24.04: md5 fb584a509787fae166276e148e7524de
set -e

VER="26Q2-1164-g08f67ee5ec"
UBU="$(lsb_release -rs)"
case "$UBU" in
    22.04) MD5="2dca4931775483eb0de8dbcfd2fbbcd8" ;;
    24.04) MD5="fb584a509787fae166276e148e7524de" ;;
    *)
        echo "ERROR: Ubuntu $UBU 用の OpenROAD $VER .deb は VaultLink にありません。" >&2
        echo "https://vaultlink.precisioninno.com/ で対応版を確認してください。" >&2
        exit 1
        ;;
esac

FILE="openroad_${VER}_amd64-ubuntu-${UBU}.deb"
URL="https://vaultlink.precisioninno.com/api/releases/${VER}/${FILE}/download"

echo "Downloading $URL"
curl -fL -o "/tmp/${FILE}" "$URL"
echo "${MD5}  /tmp/${FILE}" | md5sum -c -

apt-get install -y "/tmp/${FILE}"

echo "--- versions ---"
timeout 20 openroad -version </dev/null
timeout 20 sta -version </dev/null
echo "03_openroad: OK"
