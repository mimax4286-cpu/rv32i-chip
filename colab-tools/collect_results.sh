#!/bin/bash
# collect_results.sh -- colab200a の結果サマリを表示し、持ち帰り用
# tar.gz (final/ 一式 + フローログ) を作る
#
# GitHub Actions 版: 作った tar.gz はワークフローの後段ステップが
# チェックポイントと同じ Release へアップロードする。
cd "$(dirname "$0")/.."

RUN_DIR="librelane/runs/colab200a"
if [ ! -d "$RUN_DIR" ]; then
    echo "ERROR: $RUN_DIR がありません。フローがまだ走っていないようです。" >&2
    exit 1
fi

echo "===== final/metrics.json (抜粋) ====="
if [ -f "$RUN_DIR/final/metrics.json" ]; then
    python3 - <<'EOF'
import json
with open("librelane/runs/colab200a/final/metrics.json") as f:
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

echo "===== 持ち帰り用 tar.gz ====="
OUT="rv32i-colab200a-results.tar.gz"
if [ -f "$RUN_DIR/flow.log" ]; then
    tar czf "$OUT" -C "$RUN_DIR" final flow.log
else
    tar czf "$OUT" -C "$RUN_DIR" final
fi
ls -la "$OUT"
echo "結果ファイル: $(pwd)/$OUT (ワークフローが Release 資産へアップロードします)"
echo "collect_results: OK"
