# rv32i-librelane (GitHub Actions 実行経路)

RV32I チップ (`rv32i_soc_top`、Sky130A / LibreLane 3.0.17) の
物理設計フローを GitHub Actions のホスト型ランナーで実行するための
リポジトリ。Colab + Google Drive 経由の運用 (承認ダイアログ依存・
ランタイム喪失) を避けるために用意した経路で、設計の経緯は
設計書 `github-actions-design.md` (2026-12-06、親プロジェクト側に保管)
を参照。

前提: **公開リポジトリ** (ランナー 4 vCPU / 16 GB、実行分数無制限)、
ホスト型ランナーのみ。

## ワークフローの構造

1 ワークフロー `rv32i-librelane-colab200a` を 2 ジョブに分割し、
分割点は **GlobalRouting (GRT)**:

- **Job A**: セットアップ → フローを最初から GRT まで実行
  (`librelane -T OpenROAD.GlobalRouting`) → run dir 一式
  (`librelane/runs/colab200a`) を tar.gz 化し、**Release 資産**として
  アップロード (タグ `ckpt-colab200a-<run_id>-<run_attempt>`、
  実測約 89 MB)。
- **Job B**: Release 資産を復元 → **GRT から再開**
  (`-F OpenROAD.GlobalRouting`) して完走 → 結果
  (`rv32i-colab200a-results.tar.gz` = final/ 一式 + フローログ) を
  同じ Release へアップロード。フローログは Actions アーティファクト
  にも残る。

再開点が DRT ではなく GRT なのは、DRT-0218 (ガイド読み込み失敗) の
対策として確立した手順 (GRT 再実行でガイドを再生成する) のため。
DRT の途中状態からの再開は構造的に不可能 (DRT-1231 で実証済み)
なので、DRT の内側では分割しない。

フローは **ケースB固定** (Magic.StreamOut / WriteLEF / DRC /
SpiceExtraction、Netgen.LVS、KLayout.XOR をスキップ。GDSII は
KLayout.StreamOut が生成)。DRT は既定反復数のまま (上限変更なし)。

## 実行方法 (workflow_dispatch)

GitHub の Actions タブ → `rv32i-librelane-colab200a` →
「Run workflow」で入力 `leg` を選ぶ:

| leg | 動作 |
|---|---|
| `all` (既定) | Job A → Job B を連続実行 |
| `a-only` | Job A のみ (GRT までのチェックポイント作成) |
| `b-only` | Job B のみ。入力 `ckpt_tag` に既存のチェックポイント Release タグを指定する (DRT で落ちた試行の再挑戦用) |

セットアップ (ツール + PDK 約 2.1 GB) は actions/cache で再利用
される (キー: `gha-setup-v1-` + 版数を決めるスクリプトのハッシュ +
PDK バージョン)。キャッシュを強制的に作り直したい場合は
ワークフロー YAML のキー接頭辞 `gha-setup-v1` を上げる。

## ⚠ 既知の最大リスク: Job B が 6 時間に収まるか

GitHub ホスト型ランナーのジョブ上限は **6 時間**。Job A は
約 1.5〜2.5 時間の見込みで余裕があるが、Job B
(GRT 再実行 + アンテナ修復/STA + **DRT** + 後段) は
**五分五分で、保証できない** (設計書 §5):

- DRT (既定 64 反復) のローカル実測: widegap 条件で反復 55〜60
  到達まで約 2.5 時間 CPU、完走推定 3 時間超。末尾反復は
  1 回数十分に伸びる。現行 config (gap200) の完走総時間は未実測。
- Job B がタイムアウトすると run dir は消え、**その試行は丸ごと
  失われる** (DRT 内にチェックポイントは存在しない)。チェック
  ポイント Release から `leg=b-only` で最初から (GRT から)
  やり直すことになる。
- 上限を構造的に消す保険 (セルフホストランナー併用、有料 larger
  runners) は今回は入れていない。ホスト型でまず試し、超過する
  ようなら再検討する。

## リポジトリ構成

```
.github/workflows/rv32i-librelane-colab200a.yml   ワークフロー本体
src/                                              RTL (rv32i_soc_top ほか 5 ファイル)
librelane/                                        config.yaml / pin_order.cfg / sram_macro_bb.v
colab-tools/                                      セットアップ・検証・回収スクリプト
                                                  (Colab パッケージから移植。名称は歴史的経緯)
```

`librelane/config.yaml` はローカル環境の PDK パス
(`/home/hatch/.ciel`) を含むため、ワークフローが実行時に
`$PDK_ROOT` へ書き換えた `config_colab.yaml` を生成して使う
(Colab パッケージと同じ方式)。設計内容自体は変更していない。

## 未検証事項

- ランナー上でのセットアップスクリプト完走とケースB判定の再現。
- キャッシュ復元後に `ciel enable` が即時完了するか。
- Release 資産経由の復元 → `-F` 再開の一連の動作。
- Job B (特に DRT) が 6 時間に収まるか — 初回試行がそのまま検証になる。

RTL の検証 (make test / riscv-tests) はこのリポジトリの対象外
(親プロジェクトで実施済み)。ここはフロー実行専用の経路。
