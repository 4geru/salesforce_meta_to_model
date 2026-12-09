# salesforce_meta_to_model

[![Test](https://github.com/4geru/salesforce_meta_to_model/actions/workflows/test.yml/badge.svg)](https://github.com/4geru/salesforce_meta_to_model/actions/workflows/test.yml)

English | [日本語](README.ja.md)

`meta2model` reads Salesforce metadata (SFDX source format) and writes it out as Rails-style models (`attribute` / `validates` / methods). Rails engineers can then read an object's fields, constraints and formulas as plain Ruby.

> **Unofficial.** This gem is not affiliated with, endorsed by, or supported by Salesforce, Inc. Salesforce is a trademark of Salesforce, Inc.

## What becomes what

| Salesforce | Generated model |
|---|---|
| Field | `attribute` (with type and default) |
| Required / length / restricted picklist / Email / Url | `validates` |
| Validation rule | `validate` and a method |
| Formula field | A method named after the field |

An excerpt of a generated model:

```ruby
# Salesforce object: Product__c (Product)

module Salesforce
  class Product
    include ActiveModel::Model
    include ActiveModel::Attributes

    # == Fields ==
    attribute :code, :string            # Code__c (Product Code)
    attribute :discount_rate, :decimal  # Discount_Rate__c (Discount Rate)
    attribute :price, :decimal          # Price__c (Price)

    # == Validations ==
    validates :code, presence: true, length: { maximum: 80 }
    validates :price, presence: true, numericality: true

    # == Validation rules ==
    # Price_Positive: Price must not be negative
    #   Price__c < 0
    validate :price_positive

    def price_positive
      return if price.nil?

      errors.add(:price, "Enter a price of 0 or more") if price < 0
    end

    # == Formula fields ==
    # Discounted_Price__c (Discounted Price): Currency
    #   Price__c * (1 - Discount_Rate__c)
    def discounted_price
      return if price.nil? || discount_rate.nil?

      price * (1 - discount_rate)
    end
  end
end
```

Labels, descriptions and error messages come from your metadata as they are. Only the comments and messages written by this gem follow `--lang`.

## Requirements

- Ruby 3.2 or later
- The generated models need ActiveModel 8. The gem itself does not depend on ActiveModel

## Installation

The gem is not on RubyGems yet. Use it from the repository:

```bash
git clone https://github.com/4geru/salesforce_meta_to_model.git
cd salesforce_meta_to_model
bundle install
```

## Usage

```bash
bundle exec exe/meta2model generate <input directory> [--out DIR] [--namespace NAME] [--only A,B] [--lang LANG]

# Example: generate into app/models/salesforce from the force-app directory of an SFDX project
bundle exec exe/meta2model generate force-app --out app/models/salesforce
```

| Option | What it does |
|---|---|
| `--out DIR` | Output directory, one file per object. Without it, the result goes to standard output |
| `--namespace NAME` | Module for the generated classes. Default: `Salesforce`. Pass an empty string for none |
| `--only A,B` | Generate only the listed objects (API names) |
| `--lang LANG` | Language of comments and messages: `en` (default) or `ja`. Short form: `-l` |

The command looks for `objects/<object name>/` under the input directory and reads `*.object-meta.xml`, `*.field-meta.xml` and `*.validationRule-meta.xml`. It does not connect to an org.

## Formula translation

Formulas in validation rules and formula fields are translated to Ruby only when they use these operators and 20 functions:

- Operators: `+ - * / ^`, `= == <> != < <= > >=`, `&& || !`, `&`
- Functions: `AND` `OR` `NOT` `IF` `CASE` `ISBLANK` `ISNULL` `BLANKVALUE` `ISPICKVAL` `TEXT` `LEN` `CONTAINS` `BEGINS` `ABS` `ROUND` `MIN` `MAX` `TODAY` `NOW` `HYPERLINK`

Anything else is not translated: other functions, references through a parent such as `Account.Name`, and global variables such as `$User`. The original formula and the unsupported items are kept as a comment with `# TODO: port this by hand`, and generation continues.

## Limitations

- The output is for reading. The generated models are not guaranteed to behave the same as Salesforce
- The input is SFDX source format only. MDAPI format (a single `.object` file) and the describe API of an org are not supported
- No database migrations, no reading or writing Salesforce data, no conversion of flows, triggers or Apex
- `attribute :x, :integer` casts 1.5 to 1 on assignment, so assigning a decimal does not produce an `only_integer` error (this is how ActiveModel works)

The conversion rules are listed in [docs/conversion-rules.md](docs/conversion-rules.md) and the acceptance criteria in [docs/requirements.md](docs/requirements.md) (both in Japanese).

## Development

```bash
bundle install
bundle exec rake test
```

## License

[MIT License](LICENSE.txt)
