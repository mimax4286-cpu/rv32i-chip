#!/bin/bash
# 01_apt.sh -- GitHub Actions ランナー (Ubuntu 24.04) に apt パッケージを入れる
#
# 元は Colab 用 colab-tools/01_apt.sh。GitHub ではランナーが一般ユーザー
# のため、ワークフロー側で `sudo bash colab-tools/01_apt.sh` として実行
# する (このスクリプト自体は root 前提のまま)。
# Colab 版からの変更点: python3-venv を追加 (02_python.sh が venv を
# 作るために必要)。
#
# ローカルVMの tools/restore_tools.sh のレシピを写したもの。
#   - netgen-lvs        : Netgen 1.5.133 (jammy/noble とも 1.5.133 系)
#   - verilator         : Lint ステップ用 (版数の注意は README.md)
#   - python3-click/rich/yaml : OpenROAD 組み込み Python の odbpy 用
#   - Magic ソースビルド用の開発パッケージ一式
#   - zstd / curl / git : ciel の PDK アーカイブ展開・取得用
set -e
export DEBIAN_FRONTEND=noninteractive

apt-get update -qq
apt-get install -y -qq \
    netgen-lvs \
    verilator \
    python3-venv \
    python3-click python3-rich python3-yaml \
    build-essential tcl-dev tk-dev libcairo2-dev libncurses-dev \
    libreadline-dev \
    curl zstd git

# LibreLane は `netgen` という名前で呼ぶが、Ubuntu パッケージは
# `netgen-lvs` しか提供しないのでシンボリックリンクを作る
# (ローカルVMの restore_tools.sh と同じ手当て)。
ln -sf /usr/bin/netgen-lvs /usr/local/bin/netgen

echo "01_apt: OK"
