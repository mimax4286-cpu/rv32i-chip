#!/bin/bash
# collect_results.sh -- colab200a の結果サマリを表示し、持ち帰り用
# tar.gz (final/ 一式 + フローログ) を作る
#
# GitHub Actions 版: 作った tar.gz はワークフローの後段ステップが
# チェックポイントと同じ Release へアップロードする。
cd "$(dirname "$0")/.."

RUN_DIR="chip/runs/colab200a"
if [ ! -d "$RUN_DIR" ]; then
    echo "ERROR: $RUN_DIR がありません。フローがまだ走っていないようです。" >&2
    exit 1
fi

echo "===== final/metrics.json (抜粋) ====="
if [ -f "$RUN_DIR/final/metrics.json" ]; then
    python3 - <<'EOF'
import json
with open("chip/runs/colab200a/final/metrics.json") as f:
    m = json.load(f)
keys = [k for k in sorted(m) if any(
    s in k.lower() for s in ("drc", "violation", "slack", "wns", "tns",
                             "area", "die", "core", "util", "gds"))]
for k in keys:
    print(f"{k} = {m[k]}")
print(f"(metrics.json の総キー数: {len(m)})")
EOF
else
    echo "metrics.json がありません (フローが final まで到達していない可能性)"
fi

echo "===== GDSII ====="
ls -la "$RUN_DIR/final/gds/" 2>/dev/null || echo "final/gds/ がありません"

# GDSII の回収: フローが最終段まで到達しないと final/gds/ に昇格しないため、
# KLayout.StreamOut の出力 (58-klayout-streamout/*.klayout.gds) も tar に含める。
# (2026-12-07 実行#4: StreamOut は GDS を書いたが final/ 未昇格で回収できなかった)
GDS_REL=""
for f in "$RUN_DIR"/*-klayout-streamout/*.klayout.gds; do
    if [ -f "$f" ]; then
        GDS_REL="${f#$RUN_DIR/}"
        echo "StreamOut GDS を回収対象に追加: $GDS_REL"
        ls -la "$f"
    fi
done

echo "===== 持ち帰り用 tar.gz ====="
OUT="rv32i-colab200a-results.tar.gz"
TAR_PATHS="final"
if [ -f "$RUN_DIR/flow.log" ]; then
    TAR_PATHS="$TAR_PATHS flow.log"
fi
if [ -n "$GDS_REL" ]; then
    TAR_PATHS="$TAR_PATHS $GDS_REL"
fi

# LVS入力保存 (2026-12-16): netgen無言終了のローカル再現用に
# 抽出SPICE (Magic.SpiceExtraction) と lvs_script.lvs (Netgen.LVS)
# を含むステップディレクトリごと回収する。結果には影響しない。
for d in "$RUN_DIR"/*-magic-spiceextraction "$RUN_DIR"/*-netgen-lvs; do
    if [ -d "$d" ]; then
        TAR_PATHS="$TAR_PATHS ${d#$RUN_DIR/}"
        echo "LVS入力保存を回収対象に追加: ${d#$RUN_DIR/}"
    fi
done
tar czf "$OUT" -C "$RUN_DIR" $TAR_PATHS
ls -la "$OUT"
echo "結果ファイル: $(pwd)/$OUT (ワークフローが Release 資産へアップロードします)"
echo "collect_results: OK"
