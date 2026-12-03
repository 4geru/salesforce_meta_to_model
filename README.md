# salesforce_meta_to_model

Salesforce のメタデータ（SFDX の XML）を読み、Rails エンジニアが読み慣れた model の形（`attribute` / `validates` / メソッド）に書き出すコマンド `meta2model` を提供する gem です。生成された `.rb` を読めば、オブジェクトの項目・制約・計算式がわかります。

Reads Salesforce metadata (SFDX source format) and writes it out as Rails-style models (`attribute` / `validates` / methods), so that Rails engineers can read an object's fields, constraints and formulas as plain Ruby. See [English summary](#english-summary).

> **非公式ツールです。** この gem は Salesforce, Inc. とは無関係で、同社による提供・承認・サポートを受けていません。Salesforce は Salesforce, Inc. の商標です。
>
> **Unofficial.** This gem is not affiliated with, endorsed by, or supported by Salesforce, Inc. Salesforce is a trademark of Salesforce, Inc.

## 何が何になるか

| Salesforce | 生成される model |
|---|---|
| 項目 | `attribute`（型と既定値つき） |
| 必須・文字数・制限つき選択リスト・Email / Url | `validates` |
| 入力規則 | `validate` とメソッド |
| 数式項目 | 属性名と同じ名前のメソッド |

生成される model の例（抜粋。`--lang ja` で出力したもの）:

```ruby
# Salesforce オブジェクト: Product__c（商品）

module Salesforce
  class Product
    include ActiveModel::Model
    include ActiveModel::Attributes

    # == 項目 ==
    attribute :code, :string            # Code__c（商品コード）
    attribute :discount_rate, :decimal  # Discount_Rate__c（割引率）
    attribute :price, :decimal          # Price__c（価格）

    # == 制約 ==
    validates :code, presence: true, length: { maximum: 80 }
    validates :price, presence: true, numericality: true

    # == 入力規則 ==
    # Price_Positive: 価格は 0 以上
    #   Price__c < 0
    validate :price_positive

    def price_positive
      return if price.nil?

      errors.add(:price, "価格は 0 以上で入力してください") if price < 0
    end

    # == 数式項目 ==
    # Discounted_Price__c（割引後の価格）: Currency
    #   Price__c * (1 - Discount_Rate__c)
    def discounted_price
      return if price.nil? || discount_rate.nil?

      price * (1 - discount_rate)
    end
  end
end
```

## 動作環境

- Ruby 3.2 以上
- 生成された model を読み込む側には ActiveModel 8 系が必要です（gem 自体は ActiveModel に依存しません）

## インストール

RubyGems にはまだ公開していません。リポジトリから使います。

```bash
git clone https://github.com/4geru/salesforce_meta_to_model.git
cd salesforce_meta_to_model
bundle install
```

## 使い方

```bash
bundle exec exe/meta2model generate <入力ディレクトリ> [--out DIR] [--namespace NAME] [--only A,B] [--lang LANG]

# 例: SFDX プロジェクトの force-app から app/models/salesforce に生成する
bundle exec exe/meta2model generate force-app --out app/models/salesforce
```

| オプション | 働き |
|---|---|
| `--out DIR` | 出力先。省略すると標準出力に書き出す |
| `--namespace NAME` | クラスを置く名前空間。既定は `Salesforce`。空文字で名前空間なし |
| `--only A,B` | 指定したオブジェクトだけ生成する |
| `--lang LANG` | コメントとメッセージの言語。`en`（既定）か `ja`（日本語）。短い形は `-l` |

入力ディレクトリの下にある `objects/<オブジェクト名>/` を探し、`*.object-meta.xml` / `*.field-meta.xml` / `*.validationRule-meta.xml` を読みます。org への接続は不要です。

## 数式の変換

入力規則と数式項目の数式は、次の演算子と 20 個の関数だけ Ruby に訳します。

- 演算子: `+ - * / ^`、`= == <> != < <= > >=`、`&& || !`、`&`
- 関数: `AND` `OR` `NOT` `IF` `CASE` `ISBLANK` `ISNULL` `BLANKVALUE` `ISPICKVAL` `TEXT` `LEN` `CONTAINS` `BEGINS` `ABS` `ROUND` `MIN` `MAX` `TODAY` `NOW` `HYPERLINK`

それ以外（表にない関数、`Account.Name` のような親をたどる参照、`$User` などのグローバル変数）は訳しません。元の数式と未対応の要素名をコメントに残し、`# TODO: 手で移植する` を出します。生成は止まりません。

## 制限

- 生成物は読み物です。生成した model が Salesforce と同じ動作をすることは保証しません
- 入力は SFDX ソース形式だけです。MDAPI 形式（1 ファイルにまとまった `.object`）と org の describe API には対応していません
- DB マイグレーションの生成、Salesforce へのデータ読み書き、フロー・トリガー・Apex の変換はしません
- `attribute :x, :integer` は代入時に 1.5 を 1 に変換するので、小数を代入しても `only_integer` のエラーにはなりません（ActiveModel の仕様）

変換の規則の一覧は [docs/conversion-rules.md](docs/conversion-rules.md)、受け入れ基準は [docs/requirements.md](docs/requirements.md) にあります。

## 開発

```bash
bundle install
bundle exec rake test
```

## English summary

`meta2model` reads SFDX source files (`*.object-meta.xml`, `*.field-meta.xml`, `*.validationRule-meta.xml`) and generates one ActiveModel class per object.

- Fields become `attribute` declarations; required / length / restricted picklist / Email / Url become `validates`.
- Validation rules become `validate` methods; formula fields become instance methods.
- Formulas are translated only when they use the supported operators and 20 functions listed above. Anything else is kept as a comment with a `TODO`, and generation continues.
- Requires Ruby 3.2+. The generated models need ActiveModel 8.
- Generated comments and CLI messages are in English by default. Pass `--lang ja` for Japanese.

```bash
bundle exec exe/meta2model generate force-app --out app/models/salesforce
```

## ライセンス

[MIT License](LICENSE.txt)
