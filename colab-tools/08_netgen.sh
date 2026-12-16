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

# DEVICE詳細抑制パッチ (2026-12-16, 案A修正版):
# run #23/#24 で netgen が DEVICE不一致の整形表示
# (FormatIllegalElementClasses / ListElementClasses の断片整形) で
# 無言終了し、LVS最終判定に到達しなかった。表示とリスト詳細だけを
# 抑制し、比較・判定・JSONメトリクス (len(badelements)) は無変更。
# 適用に失敗したら即座に落とす (set -e + 明示チェック)。
cat > /tmp/netgen-device-detail-skip.patch <<'PATCH_EOF'
--- a/base/netcmp.c
+++ b/base/netcmp.c
@@ -1049,6 +1049,47 @@
   Tcl_Obj *g1obj, *g2obj, *dobj;
 
   dobj = Tcl_NewListObj(0, NULL);
+  if (!legal) {
+    /* Count-only stub: preserve illegal-class count and per-circuit
+       element counts without fragment formatting (see
+       FormatIllegalElementClasses stub). */
+    for (escan = ElementClasses; escan != NULL; escan = escan->next) {
+      if (!escan->legalpartition) {
+        struct Element *E;
+        int cnt1 = 0, cnt2 = 0;
+        Tcl_Obj *grp, *side1, *side2, *inst1, *inst2, *pins1, *pins2;
+        for (E = escan->elements; E != NULL; E = E->next)
+          if (E->graph == Circuit1->file) cnt1++; else cnt2++;
+        pins1 = Tcl_NewListObj(0, NULL);
+        Tcl_ListObjAppendElement(netgeninterp, pins1,
+            Tcl_NewStringObj("count", -1));
+        Tcl_ListObjAppendElement(netgeninterp, pins1,
+            Tcl_NewIntObj(cnt1));
+        pins2 = Tcl_NewListObj(0, NULL);
+        Tcl_ListObjAppendElement(netgeninterp, pins2,
+            Tcl_NewStringObj("count", -1));
+        Tcl_ListObjAppendElement(netgeninterp, pins2,
+            Tcl_NewIntObj(cnt2));
+        inst1 = Tcl_NewListObj(0, NULL);
+        Tcl_ListObjAppendElement(netgeninterp, inst1,
+            Tcl_NewStringObj("(device detail suppressed)", -1));
+        Tcl_ListObjAppendElement(netgeninterp, inst1, pins1);
+        inst2 = Tcl_NewListObj(0, NULL);
+        Tcl_ListObjAppendElement(netgeninterp, inst2,
+            Tcl_NewStringObj("(device detail suppressed)", -1));
+        Tcl_ListObjAppendElement(netgeninterp, inst2, pins2);
+        side1 = Tcl_NewListObj(0, NULL);
+        Tcl_ListObjAppendElement(netgeninterp, side1, inst1);
+        side2 = Tcl_NewListObj(0, NULL);
+        Tcl_ListObjAppendElement(netgeninterp, side2, inst2);
+        grp = Tcl_NewListObj(0, NULL);
+        Tcl_ListObjAppendElement(netgeninterp, grp, side1);
+        Tcl_ListObjAppendElement(netgeninterp, grp, side2);
+        Tcl_ListObjAppendElement(netgeninterp, dobj, grp);
+      }
+    }
+    return dobj;
+  }
   for (escan = ElementClasses; escan != NULL; escan = escan->next) {
     if (legal == escan->legalpartition) {
       struct Element *E;
@@ -1621,6 +1662,10 @@
 
 void FormatIllegalElementClasses()
 {
+  /* Display-only stub: DEVICE mismatch detail is suppressed;
+     comparison, verdict and metrics paths are unchanged. */
+  Fprintf(stdout, "DEVICE mismatches: detail suppressed by local patch.\n");
+  return;
   struct FormattedList **elist1, **elist2;
   struct ElementClass *escan;
   int found, numlists1, numlists2, n1, n2, n, f1, f2, i, maxf;
PATCH_EOF
patch -p1 --dry-run < /tmp/netgen-device-detail-skip.patch
patch -p1 < /tmp/netgen-device-detail-skip.patch
grep -q "detail suppressed by local patch" base/netcmp.c
echo "08_netgen: DEVICE-detail-skip patch applied"

./configure
make -j"$(nproc)"

# シンボリックリンク越しに apt 版を上書きしないよう先に外す
rm -f /usr/local/bin/netgen
make install

echo "--- installed ---"
echo "quit" | timeout 30 netgen -batch 2>&1 | head -3 || true
ls -l /usr/local/bin/netgen
echo "08_netgen: OK"
