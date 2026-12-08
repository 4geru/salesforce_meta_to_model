# Changelog

## Unreleased

- 生成するコメントと CLI のメッセージを英語／日本語で切り替えられるようにした（`--lang`）。既定を英語に変えた
- 文言の持ち方を Hash 定数から `i18n` gem + `locales/*.yml` に変えた（出力は変わらない）。実行時の依存に `i18n` が加わる

## 0.1.0

最初のバージョン。

- `meta2model generate <入力ディレクトリ> [--out DIR] [--namespace NAME] [--only A,B]`
- SFDX ソース形式の項目・入力規則・数式項目を読み、ActiveModel 形式の `.rb` を生成する
- 項目は `attribute`、必須・文字数・制限つき選択リスト・Email / Url は `validates` に変換する
- 入力規則は `validate` とメソッド、数式項目はメソッドに変換する
- 数式は演算子と 20 個の関数だけ Ruby に訳し、訳せない式は元の数式をコメントに残して TODO にする
