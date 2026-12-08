# 受け入れ基準 — SalesforceMetaToModel gem（meta2model）


## 目的

Salesforce のメタデータ（SFDX の XML）を、Rails エンジニアが読み慣れた model の形（`attribute` / `validates` / メソッド）に書き出す gem を作る。Salesforce を知らない Rails エンジニアが、生成された `.rb` を読むだけでオブジェクトの項目・制約・計算式をつかめる状態を目指す。

## 対象と対象外

| | 内容 |
|---|---|
| 対象 | カスタム/標準オブジェクトの項目定義、入力規則、数式項目 |
| 入力 | SFDX ソース形式の XML（`*.object-meta.xml` / `*.field-meta.xml` / `*.validationRule-meta.xml`） |
| 出力 | ActiveModel 形式の `.rb` ファイル（1 オブジェクト 1 ファイル） |
| 対象外 | org への接続（describe API）、DB マイグレーションの生成、Salesforce へのデータ読み書き、フロー・トリガー・Apex の変換、MDAPI 形式（1 ファイルにまとまった `.object`） |

生成物は「読み物」であり、生成した model で Salesforce と同じ動作を保証するものではない。

## 受け入れ基準（EARS）

### R1. CLI

- R1.1 WHEN ユーザーが `meta2model generate <入力ディレクトリ> --out <出力ディレクトリ>` を実行する THEN system SHALL 入力ディレクトリ配下の `objects/<オブジェクト名>/` をすべて見つけ、オブジェクトごとに 1 つの `.rb` を出力ディレクトリに書き出す
- R1.2 WHEN `--out` を省略する THEN system SHALL 生成したコードを標準出力に書き出す
- R1.3 WHEN `--namespace <名前>` を指定する THEN system SHALL クラスをその名前空間の下に置く（既定は `Salesforce`）
- R1.4 WHEN `--only <オブジェクト名,...>` を指定する THEN system SHALL 指定したオブジェクトだけを生成する
- R1.5 IF 入力ディレクトリにオブジェクトが 1 つも見つからない THEN system SHALL エラー文を標準エラーに出し、0 以外の終了コードで終わる
- R1.6 WHEN 生成が終わる THEN system SHALL オブジェクトごとの項目数・入力規則数・数式項目数と、Ruby に訳せなかった数式の件数を表示する

### R2. 命名

- R2.1 WHEN オブジェクト名をクラス名にする THEN system SHALL 接尾辞 `__c` / `__mdt` を外しキャメルケースにする（`Article_Tag__c` → `ArticleTag`、`LINE_Settings__mdt` → `LineSettings`）
- R2.2 WHEN 項目名を属性名にする THEN system SHALL 接尾辞 `__c` を外しスネークケースにする（`Annual_Revenue__c` → `annual_revenue`、`AnnualRevenue` → `annual_revenue`）
- R2.3 WHEN 属性・メソッド・入力規則を書き出す THEN system SHALL 元の API 参照名と表示ラベルをコメントに残す
- R2.4 WHEN クラスを書き出す THEN system SHALL ファイルの先頭に、自動生成であることと元のオブジェクトの API 参照名・ラベルをコメントで書く

### R3. 項目 → attribute

- R3.1 WHEN 数式ではない項目を読む THEN system SHALL 次の対応で `attribute` を書き出す

| Salesforce の型 | attribute の型 |
|---|---|
| Text / TextArea / LongTextArea / Html / Email / Phone / Url / Picklist / AutoNumber | `:string` |
| Number（小数桁 0） | `:integer` |
| Number（小数桁 1 以上）/ Currency / Percent | `:decimal` |
| Checkbox | `:boolean` |
| Date | `:date` |
| DateTime | `:datetime` |
| Time | `:time` |
| MultiselectPicklist | 配列（選択値のリスト） |
| Lookup / MasterDetail | `:string`（`<関連名>_id`。参照先はコメントと `belongs_to` 相当のコメントで示す） |

- R3.2 WHEN 項目に既定値（リテラル）がある THEN system SHALL `default:` を付ける
- R3.3 IF 上の表にない型の項目を読む THEN system SHALL `:string` として書き出し、元の型名をコメントに残す（生成は止めない）

### R4. 項目の制約 → validates

- R4.1 WHEN 項目が必須（`required` が true、または MasterDetail）THEN system SHALL `presence: true` を書き出す（Checkbox は除く）
- R4.2 WHEN 文字列型の項目に `length` がある THEN system SHALL `length: { maximum: n }` を書き出す
- R4.3 WHEN Picklist に選択値が定義されている AND 制限つき選択リストである THEN system SHALL `inclusion: { in: [...] }` を書き出す。制限つきでない場合は選択値をコメントで並べる
- R4.4 WHEN 項目が `unique` THEN system SHALL `uniqueness: true` 相当をコメントで書き出す（ActiveModel 単体では検証できないため）
- R4.5 WHEN Number / Currency / Percent に `precision` / `scale` がある THEN system SHALL `numericality` と桁数のコメントを書き出す
- R4.6 WHEN Email / Url 型である THEN system SHALL `format:` を書き出す

### R5. 数式の変換（入力規則と数式項目で共通）

- R5.1 WHEN 数式が次の要素だけでできている THEN system SHALL Ruby の式に訳す
  - リテラル（数値・文字列・TRUE/FALSE・NULL）、同じオブジェクトの項目参照
  - 演算子: `+ - * / ^`、`= == <> != < <= > >=`、`&& || !`、`&`（文字列結合）
  - 関数: `AND` `OR` `NOT` `IF` `ISBLANK` `ISNULL` `ISPICKVAL` `TEXT` `LEN` `BLANKVALUE` `CONTAINS` `BEGINS` `ABS` `ROUND` `MIN` `MAX` `TODAY` `NOW` `CASE` `HYPERLINK`（`HYPERLINK` はリンク先の URL だけを返し、表示文字はコメントに残す）
- R5.2 IF 数式に上記以外の関数、または親オブジェクトをたどる参照（`Account.Name` など）・`$User` などのグローバル変数が含まれる THEN system SHALL Ruby に訳さず、元の数式と「未対応の要素」の名前をコメントに残し、`TODO` を書き出す
- R5.3 IF 数式を構文解析できない THEN system SHALL R5.2 と同じ扱いにし、生成は止めない
- R5.4 WHEN 数式を Ruby に訳す THEN system SHALL 元の数式をメソッドの直前のコメントに残す

### R6. 入力規則 → validate

- R6.1 WHEN 有効な入力規則を読む AND 数式が訳せる THEN system SHALL `validate :<ルール名のスネークケース>` と、条件が真のとき `errors.add` するメソッドを書き出す
- R6.2 WHEN 入力規則に表示先の項目（`errorDisplayField`）がある THEN system SHALL その属性にエラーを付ける。無ければ `:base` に付ける
- R6.3 WHEN 入力規則が無効（`active` が false）THEN system SHALL コメントとしてだけ書き出す

### R7. 数式項目 → メソッド

- R7.1 WHEN 数式項目を読む AND 数式が訳せる THEN system SHALL `attribute` ではなく、属性名と同じ名前のインスタンスメソッドを書き出す
- R7.2 WHEN 数式項目を書き出す THEN system SHALL 戻り値の型（Text / Number / Checkbox など）をコメントに残す
- R7.3 IF 数式が訳せない THEN system SHALL R5.2 の形でコメントと TODO を書き出す

### R8. 生成物の品質

- R8.1 WHEN 生成された `.rb` を `ruby -c` にかける THEN system SHALL 構文エラーのないコードを出している
- R8.2 WHEN 同じ入力で 2 回生成する THEN system SHALL 同じ内容を出す（項目・入力規則の順序は API 参照名の昇順で固定）
- R8.3 WHEN 生成された model を `activemodel` だけを入れた環境で読み込む THEN system SHALL `new` と `valid?` が例外なく動く

### R9. gem としての形

- R9.1 system SHALL `bundle exec rake` でテスト（fixture の XML → 期待する `.rb`）が通る gem である
- R9.2 system SHALL gem の実行時の依存を標準ライブラリと rexml と i18n にとどめる（activemodel は生成された model を読み込む側とテストでだけ必要）
- R9.3 WHEN 実際の Salesforce プロジェクトの SFDX ソース（環境変数 `META2MODEL_REAL_SRC` で指定）を入力にして実行する THEN system SHALL 全オブジェクトをエラーなく生成する

## 初版の範囲

- gem 名は `salesforce_meta_to_model`、実行ファイル名は `meta2model`
- RubyGems へは公開しない（`gem build` が通るところまで）
- rails generator は作らない（CLI のみ）
