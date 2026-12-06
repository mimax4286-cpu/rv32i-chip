#!/bin/bash
# 04_klayout.sh -- KLayout 本体バイナリを入れる
#
# GitHub Actions 版: apt 導入のためワークフロー側で sudo 実行される。
# Colab 版からの変更点は末尾の chown のみ (sudo で作った colab-bin/ を
# 後段の非 sudo スクリプトが書けるよう所有者を戻す)。
#
# ローカルVMのフローが使った KLayout バイナリは Ubuntu パッケージの
# 0.28.16。Ubuntu 版数で入手経路が変わる:
#   - Ubuntu 24.04: apt の klayout が 0.28.16 (ローカルと完全一致。
#     GitHub ランナーは ubuntu-24.04 なので通常はこちら)
#   - Ubuntu 22.04: apt は 0.26.2 と古いため、klayout.org 公式の
#     0.28.17 .deb を使う (0.28.16 の同サイト配布は終了済み。
#     パッチ版 1 つ新しいだけだが、版数差として明記する)
#
# 注意: pip の klayout パッケージ (0.30.14、LibreLane の Python 依存)
# も `klayout` コマンドを入れるため、そのままだとそちらが優先されて
# しまう。フロー実行時はワークフローが colab-bin/ を PATH 先頭に置き、
# このスクリプトが作るシンボリックリンク経由で .deb 版バイナリ
# (0.28.x) を確実に使わせる。
# (ローカルVMでも pip 版 0.30.14 と .deb 版 0.28.16 が共存し、
#   .deb 版でフローが完走した実績がある。)
set -e
cd "$(dirname "$0")/.."
mkdir -p colab-bin

UBU="$(lsb_release -rs)"
case "$UBU" in
    24.04)
        apt-get install -y -qq klayout
        ;;
    22.04)
        KFILE="klayout_0.28.17-1_amd64.deb"
        curl -fL -o "/tmp/${KFILE}" \
            "https://www.klayout.org/downloads/Ubuntu-22/${KFILE}"
        apt-get install -y "/tmp/${KFILE}"
        ;;
    *)
        echo "ERROR: Ubuntu $UBU 用の KLayout 入手順が未定義です。" >&2
        exit 1
        ;;
esac

ln -sf /usr/bin/klayout colab-bin/klayout

# sudo 実行時は colab-bin/ が root 所有になる。05_yosys_shim.sh など
# 後段の非 sudo スクリプトがここへ書けるよう、所有者を実行ユーザーへ
# 戻す (GitHub 固有の手当て)。
if [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ]; then
    chown -R "$SUDO_USER" colab-bin
fi

timeout 20 colab-bin/klayout -v </dev/null
echo "04_klayout: OK"
