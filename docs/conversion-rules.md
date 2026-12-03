# 変換の規則

## 名前

| API 参照名 | Ruby |
|---|---|
| `Article_Tag__c` / `LINE_Settings__mdt` | `ArticleTag` / `LineSettings`（接尾辞 `__c` `__mdt` を外す） |
| `Annual_Revenue__c` / `AnnualRevenue` / `URL__c` | `annual_revenue` / `annual_revenue` / `url` |
| `Author__c`（Lookup / MasterDetail）/ `AccountId` | `author_id` / `account_id` |
| 予約語になる名前（`Class__c`） | `class_` |
| 同じ属性名がぶつかる | 後の方に `_2` を付け、警告を出す |

## 型 → attribute

| Salesforce の型 | attribute |
|---|---|
| Text / TextArea / LongTextArea / Html / Email / Phone / Url / Picklist / AutoNumber | `:string` |
| Number（小数桁 0） | `:integer` |
| Number（小数桁あり）/ Currency / Percent | `:decimal` |
| Checkbox / Date / DateTime / Time | `:boolean` / `:date` / `:datetime` / `:time` |
| MultiselectPicklist | 型なし、既定値 `-> { [] }` |
| Lookup / MasterDetail | `:string`（`<名前>_id`） |
| 上にない型 | `:string` + 元の型名をコメント |

既定値はリテラル（数値・真偽値・文字列）だけ `default:` にする。数式の既定値はコメントに残す。

## 設定 → validates

| 設定 | validates |
|---|---|
| 必須 / MasterDetail（Checkbox は除く） | `presence: true` |
| 文字数 | `length: { maximum: n }` |
| 制限つき選択リスト | `inclusion: { in: [...] }`（グローバル値セットは入力ディレクトリ内から解決） |
| Number / Currency / Percent | `numericality`（整数は `only_integer: true`）+ 桁数のコメント |
| Email / Url | `format:` |
| 必須でなく inclusion / numericality / format がある | `allow_blank: true` を足す |
| ユニーク / 制限なしの選択リスト | コメントのみ |

## 数式（入力規則と数式項目で共通）

訳すのは次の演算子と 20 個の関数だけ。

- 演算子: `+ - * / ^`、`= == <> != < <= > >=`、`&& || !`、`&`
- 関数: `AND` `OR` `NOT` `IF` `CASE` `ISBLANK` `ISNULL` `BLANKVALUE` `ISPICKVAL` `TEXT` `LEN` `CONTAINS` `BEGINS` `ABS` `ROUND` `MIN` `MAX` `TODAY` `NOW` `HYPERLINK`

| 数式 | Ruby | 理由 |
|---|---|---|
| `a / b` | `a.fdiv(b)` | Ruby の整数どうしの `/` は切り捨てになる |
| `a & b` | `a.to_s + b.to_s` | |
| `HYPERLINK(url, label, target)` | `url` | 表示文字はコメントに残す |
| 最上位の `CASE` | 複数行の `case ... when ... end` | |

- 括弧は Ruby の優先順位を見て必要なときだけ付ける
- 表にない関数、親をたどる参照（`Account.Name`）、`$User` などのグローバル変数、構文エラーは訳さない。元の数式と未対応の要素名をコメントに残し、`# TODO: 手で移植する` を出す。生成は止めない
- 算術・大小比較に使う項目が nil なら、メソッドの先頭で戻る（`new` 直後の `valid?` で落ちないため）。Salesforce の「空白を 0 として扱う」設定とは挙動が一致しない
- 数式が参照する項目が XML に無い場合（`Name` などの標準項目）は、型なしの `attribute` を補う

## 入力規則と数式項目

- 入力規則: `validate :<ルール名のスネークケース>` とメソッド。エラーは表示先の項目に、無ければ `:base` に付ける。無効なルールはコメントだけ
- 数式項目: `attribute` ではなく、属性名と同じ名前のメソッド
