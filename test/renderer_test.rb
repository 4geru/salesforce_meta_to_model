# frozen_string_literal: true

require "test_helper"
require "salesforce_meta_to_model/renderer"

class RendererTest < Minitest::Test

  def setup
    SalesforceMetaToModel::Messages.lang = "ja"
  end

  def teardown
    SalesforceMetaToModel::Messages.lang = SalesforceMetaToModel::Messages::DEFAULT
  end
  S = SalesforceMetaToModel
  R = S::Renderer

  HEAD = <<~RUBY
    # frozen_string_literal: true
    #
    # このファイルは salesforce_meta_to_model が生成しました。手で編集しないでください。
  RUBY

  def field(api, type: "Text", **opts)
    S::FieldDef.new(api_name: api, label: opts.delete(:label), type: type, **opts)
  end

  def rule(api, formula, **opts)
    defaults = { active: true, error_message: "エラー", error_display_field: nil, description: nil }
    S::ValidationRuleDef.new(api_name: api, formula: formula, **defaults.merge(opts))
  end

  def obj(api = "Foo__c", label: "フー", fields: [], rules: [])
    S::ObjectDef.new(api_name: api, label: label, fields: fields, validation_rules: rules)
  end

  def render(object, **opts)
    R.render(object, **opts)
  end

  # クラスの中身（include 2 行の後）だけを取り出す。class 直下の字下げ 4 を外して返す。
  def body(object, **opts)
    lines = render(object, **opts).source.lines
    start = lines.index { |l| l =~ /^\s*class / }
    inner = lines[(start + 4)..-3]
    inner.map { |l| l.sub(/\A {4}/, "") }.join
  end

  # ---- 7.1 ヘッダ・namespace ----

  def test_R2_4_header_comment_with_label
    src = render(obj("Product__c", label: "商品")).source
    assert_equal <<~RUBY, src
      #{HEAD.chomp}
      # Salesforce オブジェクト: Product__c（商品）

      module Salesforce
        class Product
          include ActiveModel::Model
          include ActiveModel::Attributes
        end
      end
    RUBY
  end

  def test_R2_4_header_comment_without_label
    src = render(obj("Product__c", label: nil)).source
    assert_includes src, "# Salesforce オブジェクト: Product__c\n"
    refute_includes src, "（"
  end

  def test_R2_4_namespace_nil_and_empty_have_no_module
    [nil, ""].each do |ns|
      assert_equal <<~RUBY, render(obj("Product__c"), namespace: ns).source
        #{HEAD.chomp}
        # Salesforce オブジェクト: Product__c（フー）

        class Product
          include ActiveModel::Model
          include ActiveModel::Attributes
        end
      RUBY
    end
  end

  def test_R2_4_nested_namespace
    src = render(obj("Order_Item__c"), namespace: "Crm::Salesforce").source
    assert_includes src, <<~RUBY
      module Crm
        module Salesforce
          class OrderItem
            include ActiveModel::Model
            include ActiveModel::Attributes
          end
        end
      end
    RUBY
  end

  def test_R2_4_source_ends_with_single_newline
    src = render(obj).source
    assert src.end_with?("end\n")
    refute src.end_with?("\n\n")
  end

  # ---- 7.2 項目 ----

  def test_R2_3_attribute_lines_type_default_and_aligned_comments
    fields = [
      field("A__c", label: "あ"),
      field("Is_Active__c", type: "Checkbox", label: "有効", default: "true"),
      field("Tags__c", type: "MultiselectPicklist", label: "タグ", picklist_values: %w[x]),
      field("Raw__c", type: "Location", label: nil)
    ]
    assert_equal <<~RUBY, body(obj(fields: fields)).lines.first(5).join
      # == 項目 ==
      attribute :a, :string                          # A__c（あ）
      attribute :is_active, :boolean, default: true  # Is_Active__c（有効）
      attribute :tags, default: -> { [] }            # Tags__c（タグ） / Salesforce 上は ; 区切りの文字列
      attribute :raw, :string                        # Raw__c / 元の型: Location
    RUBY
  end

  def test_R2_3_reference_field_gets_id_suffix_and_comment
    fields = [field("Category__c", type: "Lookup", label: "カテゴリ", reference_to: "Category__c")]
    assert_includes body(obj(fields: fields)),
                    "attribute :category_id, :string  # Category__c（カテゴリ） / Category__c を参照\n"
  end

  def test_R5_4_missing_field_from_formula_field_is_added
    fields = [field("Price__c", type: "Currency", label: "価格"),
              field("Owner_Tax__c", type: "Currency", label: "税", formula: "Price__c + OwnerId")]
    text = body(obj(fields: fields))
    assert_includes text, "attribute :price, :decimal  # Price__c（価格）\n"
    assert_includes text, "attribute :owner_id         # OwnerId / 数式から参照（XML に定義なし）\n"
  end

  def test_R5_4_missing_field_from_rule_without_duplicates
    rules = [rule("R1", "Foo_Id > 0 && OwnerId = null"), rule("R2", "OwnerId = null")]
    text = body(obj(rules: rules))
    assert_equal 1, text.scan("attribute :owner_id").size
    assert_includes text, "attribute :foo_id"
    assert_includes text, "# Foo_Id / 数式から参照（XML に定義なし）"
    assert_operator text.index("attribute :foo_id"), :<, text.index("attribute :owner_id")
  end

  def test_R5_4_id_itself_is_not_given_id_suffix
    text = body(obj(fields: [field("A__c", formula: "Id")]))
    assert_includes text, "attribute :id "
    refute_includes text, "attribute :id_id"
  end

  def test_R5_4_no_missing_field_from_untranslatable_formula
    fields = [field("A__c", formula: "Owner.Name + Zzz__c + $User.Id")]
    refute_includes body(obj(fields: fields)), "XML に定義なし"
    refute_includes body(obj(fields: fields)), "== 項目 =="
  end

  def test_R5_4_no_missing_field_from_inactive_rule
    text = body(obj(rules: [rule("Off", "Zzz__c > 0", active: false)]))
    refute_includes text, "XML に定義なし"
  end

  def test_R5_4_known_field_is_not_added_even_with_different_case
    fields = [field("Price__c", type: "Currency", label: "価格")]
    text = body(obj(fields: fields, rules: [rule("R", "price__c < 0")]))
    assert_equal 1, text.scan("attribute :price").size
  end

  def test_R2_3_duplicate_attribute_names_get_suffix_and_warning
    fields = [field("Foo__c", label: "a"), field("Foo_Id", label: "b"),
              field("Parent__c", type: "Lookup", reference_to: "X__c"), field("Parent_Id__c", label: "c")]
    result = render(obj("Bar__c", fields: fields))
    assert_includes result.source, "attribute :foo_id, :string"
    assert_includes result.source, "attribute :parent_id, :string"
    assert_includes result.source, "attribute :parent_id_2, :string"
    assert_equal ["Bar__c: 属性名 parent_id が重複しています"], result.warnings
  end

  def test_R2_3_warnings_empty_without_collision
    assert_empty render(obj(fields: [field("A__c")])).warnings
  end

  # ---- 7.3 制約 ----

  def test_R2_3_validates_single_line
    f = field("Code__c", required: true, length: 80, label: "コード")
    assert_includes body(obj(fields: [f])),
                    "# == 制約 ==\nvalidates :code, presence: true, length: { maximum: 80 }\n"
  end

  def test_R2_3_comments_only_field
    f = field("Size__c", type: "Picklist", picklist_values: %w[S M], restricted: false)
    assert_includes body(obj(fields: [f])), "# == 制約 ==\n# size: 選択値（制限なし）: S, M\n"
  end

  def test_R2_3_validates_and_comments_in_order
    f = field("Price__c", type: "Currency", required: true, precision: 16, scale: 2, unique: true)
    assert_includes body(obj(fields: [f])), <<~RUBY
      # == 制約 ==
      validates :price, presence: true, numericality: true
      # price: ユニーク（ActiveModel 単体では検証できない）
      # price: 整数部 14 桁・小数部 2 桁
    RUBY
  end

  def test_R2_3_field_without_options_or_comments_prints_nothing
    text = body(obj(fields: [field("A__c"), field("B__c", type: "Checkbox")]))
    refute_includes text, "== 制約 =="
    refute_includes text, "validates"
  end

  def test_R2_3_validation_uses_deduped_name
    fields = [field("Foo__c", required: true), field("Foo", required: true)]
    text = body(obj(fields: fields))
    assert_includes text, "validates :foo, presence: true\nvalidates :foo_2, presence: true"
  end

  # ---- 7.4 入力規則 ----

  def test_R6_1_translated_rule_with_display_field_and_nil_guard
    fields = [field("Price__c", type: "Currency")]
    r = rule("Price_Positive", "Price__c < 0", description: "価格は 0 以上", error_display_field: "Price__c",
                                               error_message: "価格は 0 以上で入力してください")
    assert_includes body(obj(fields: fields, rules: [r])), <<~RUBY
      # == 入力規則 ==
      # Price_Positive: 価格は 0 以上
      #   Price__c < 0
      #   ※ Salesforce の「空白を 0 として扱う」設定とは挙動が異なります
      validate :price_positive

      def price_positive
        return if price.nil?

        errors.add(:price, "価格は 0 以上で入力してください") if price < 0
      end
    RUBY
  end

  def test_R6_2_error_goes_to_base_without_display_field
    fields = [field("A__c", type: "Checkbox")]
    r = rule("Need_A", "A__c = FALSE", description: "A が必要", error_message: "A を入れて")
    assert_includes body(obj(fields: fields, rules: [r])), <<~RUBY
      # Need_A: A が必要
      #   A__c = FALSE
      validate :need_a

      def need_a
        errors.add(:base, "A を入れて") if a == false
      end
    RUBY
  end

  def test_R6_1_rule_without_description
    text = body(obj(rules: [rule("No_Desc", "Zzz__c = TRUE")]))
    assert_includes text, "# No_Desc\n#   Zzz__c = TRUE\n"
  end

  def test_R6_3_untranslatable_rule_has_todo_and_no_method
    r = rule("Owner_Check", "OwnerId <> $User.Id", description: "所有者だけ", error_message: "所有者だけです")
    text = body(obj(rules: [r]))
    assert_includes text, <<~RUBY
      # Owner_Check: 所有者だけ（未対応の要素: $User.Id）
      #   OwnerId <> $User.Id
      #   エラー: 所有者だけです
      # TODO: 手で移植する
    RUBY
    refute_includes text, "validate :"
    refute_includes text, "def "
  end

  def test_R6_3_inactive_rule_is_not_translated
    r = rule("Old", "Stock__c > 9999", active: false, description: "廃止", error_message: "多すぎ")
    text = body(obj(rules: [r]))
    assert_includes text, <<~RUBY
      # Old: 廃止（無効な入力規則）
      #   Stock__c > 9999
      #   エラー: 多すぎ
    RUBY
    refute_includes text, "validate"
    refute_includes text, "TODO"
  end

  def test_R6_1_multiline_formula_comment_keeps_relative_indent
    r = rule("Multi", "AND(\n  Zzz__c > 0,\n\n  Yyy__c > 0\n)")
    text = body(obj(rules: [r]))
    assert_includes text, "#   AND(\n#     Zzz__c > 0,\n#     Yyy__c > 0\n#   )\n"
  end

  def test_R6_2_error_message_with_quote_and_interpolation_is_escaped
    r = rule("Esc", "Zzz__c > 0", error_message: "a\"b\#{c} \#$d \\ e")
    src = render(obj(rules: [r])).source
    assert_includes src, 'errors.add(:base, "a\\"b\\#{c} \\#$d \\\\ e") if'
    assert RubyVM::InstructionSequence.compile(src)
  end

  def test_R6_2_error_message_round_trips_through_ruby
    msg = "a\"b\#{c} \#$d \\ e\nf"
    src = render(obj(rules: [rule("Esc", "Zzz__c > 0", error_message: msg)])).source
    literal = src[/errors\.add\(:base, (".*")\) if/, 1]
    assert_equal msg, eval(literal) # rubocop:disable Security/Eval
  end

  def test_R6_2_rule_method_name_clash_gets_rule_suffix
    fields = [field("Price__c", type: "Currency"), field("Price_Check__c", type: "Currency", formula: "Price__c")]
    rules = [rule("Price_Check", "Price__c < 0"), rule("price", "Zzz__c")]
    text = body(obj(fields: fields, rules: rules))
    assert_includes text, "validate :price_check_rule"
    assert_includes text, "def price_check_rule"
    assert_includes text, "validate :price_rule"
    assert_includes text, "def price_check\n"
  end

  def test_R6_2_top_level_case_rule
    fields = [field("Status__c", type: "Picklist")]
    r = rule("Case_Rule", "CASE(Status__c, \"a\", TRUE, FALSE)", error_message: "NG")
    text = body(obj(fields: fields, rules: [r]))
    assert_includes text, <<~RUBY
      def case_rule
        invalid =
          case status
          when "a" then true
          else false
          end
        errors.add(:base, "NG") if invalid
      end
    RUBY
  end

  def test_R6_2_case_rule_adds_error_to_display_field
    fields = [field("Status__c", type: "Picklist")]
    r = rule("Case_Rule", "CASE(Status__c, \"a\", TRUE, FALSE)", error_display_field: "Status__c")
    source = render(obj(fields: fields, rules: [r])).source
    assert RubyVM::InstructionSequence.compile(source)
    assert_includes source, "errors.add(:status, \"エラー\") if invalid"
  end

  def test_R6_1_rules_are_separated_by_one_blank_line
    text = body(obj(rules: [rule("A", "Zzz__c = 1"), rule("B", "Zzz__c = 2")]))
    assert_includes text, "  errors.add(:base, \"エラー\") if zzz == 1\nend\n\n# B\n"
  end

  # ---- 7.5 数式項目 ----

  def test_R7_1_translated_formula_with_nil_guard
    fields = [field("Price__c", type: "Currency"), field("Discount_Rate__c", type: "Percent"),
              field("Discounted_Price__c", type: "Currency", label: "割引後の価格",
                                           formula: "Price__c * (1 - Discount_Rate__c)")]
    assert_includes body(obj(fields: fields)), <<~RUBY
      # == 数式項目 ==
      # Discounted_Price__c（割引後の価格）: Currency
      #   Price__c * (1 - Discount_Rate__c)
      #   ※ Salesforce の「空白を 0 として扱う」設定とは挙動が異なります
      def discounted_price
        return if price.nil? || discount_rate.nil?

        price * (1 - discount_rate)
      end
    RUBY
  end

  def test_R7_1_translated_formula_without_nil_guard_and_without_label
    fields = [field("Name_Copy__c", formula: "\"x\"")]
    assert_includes body(obj(fields: fields)), <<~RUBY
      # == 数式項目 ==
      # Name_Copy__c: Text
      #   "x"
      def name_copy
        "x"
      end
    RUBY
  end

  def test_R7_2_notes_are_printed_before_nil_guard_note
    fields = [field("Website__c", type: "Url"),
              field("Product_Link__c", label: "商品リンク",
                                       formula: "HYPERLINK(Website__c, \"商品ページを開く\", \"_blank\")")]
    assert_includes body(obj(fields: fields)), <<~RUBY
      # Product_Link__c（商品リンク）: Text
      #   HYPERLINK(Website__c, "商品ページを開く", "_blank")
      #   表示文字: "商品ページを開く"
      def product_link
        website
      end
    RUBY
  end

  def test_R7_1_top_level_case_formula_has_indented_multiline_body
    fields = [field("Status__c", type: "Picklist"),
              field("Label__c", label: "表示", formula: "CASE(Status__c, \"a\", \"A\", \"b\", \"B\", \"?\")")]
    text = body(obj(fields: fields))
    assert_includes text, <<~RUBY
      def label
        case status
        when "a" then "A"
        when "b" then "B"
        else "?"
        end
      end
    RUBY
    assert RubyVM::InstructionSequence.compile(render(obj(fields: fields)).source)
  end

  def test_R7_3_untranslatable_formula_has_todo_and_no_method
    fields = [field("Owner_Name__c", label: "所有者名", formula: "Owner.Name")]
    text = body(obj(fields: fields))
    assert_includes text, <<~RUBY
      # == 数式項目 ==
      # Owner_Name__c（所有者名）: Text（未対応の要素: Owner.Name）
      #   Owner.Name
      # TODO: 手で移植する
    RUBY
    refute_includes text, "def "
  end

  def test_R7_1_formulas_are_separated_by_one_blank_line_in_given_order
    fields = [field("A__c", formula: "\"a\""), field("B__c", formula: "Owner.Name")]
    text = body(obj(fields: fields))
    assert_includes text, "  \"a\"\nend\n\n# B__c: Text"
  end

  def test_R7_1_formula_field_uses_deduped_method_name
    fields = [field("Foo__c", label: "a"), field("Foo", formula: "\"x\"")]
    assert_includes body(obj(fields: fields)), "def foo_2\n"
  end

  # ---- 7.6 節の有無 ----

  def test_R2_3_only_fields_section
    text = body(obj(fields: [field("A__c")]))
    assert_includes text, "== 項目 =="
    ["== 制約 ==", "== 入力規則 ==", "== 数式項目 =="].each { |h| refute_includes text, h }
  end

  def test_R7_1_only_formula_section
    text = body(obj(fields: [field("A__c", formula: "\"a\"")]))
    assert text.start_with?("# == 数式項目 ==\n"), text
    ["== 項目 ==", "== 制約 ==", "== 入力規則 =="].each { |h| refute_includes text, h }
  end

  def test_R2_3_no_sections_at_all_gives_bare_class
    src = render(obj("Foo__c", label: nil)).source
    assert_includes src, "    include ActiveModel::Attributes\n  end\nend\n"
  end

  def test_R2_3_sections_are_in_fixed_order_with_one_blank_line_between
    fields = [field("A__c", required: true), field("B__c", formula: "\"b\"")]
    text = body(obj(fields: fields, rules: [rule("R", "Zzz__c = 1")]))
    headings = text.scan(/^# == .* ==$/)
    assert_equal ["# == 項目 ==", "# == 制約 ==", "# == 入力規則 ==", "# == 数式項目 =="], headings
    refute_match(/\n\n\n/, text)
    headings.drop(1).each { |h| assert_includes text, "\n\n#{h}\n" }
  end

  # ---- Stats ----

  def test_R8_1_stats_counts
    fields = [field("A__c"), field("B__c", formula: "\"b\""), field("C__c", formula: "Owner.Name")]
    rules = [rule("Ok", "A__c = 1"), rule("Bad", "$User.Id = 1"), rule("Off", "$User.Id = 1", active: false)]
    stats = render(obj(fields: fields, rules: rules)).stats
    assert_equal 1, stats.fields
    assert_equal 3, stats.validation_rules
    assert_equal 2, stats.formulas
    assert_equal 2, stats.untranslated
  end

  def test_R8_1_stats_for_empty_object
    stats = render(obj).stats
    assert_equal [0, 0, 0, 0], [stats.fields, stats.validation_rules, stats.formulas, stats.untranslated]
  end

  # ---- fixture ----

  FIXTURE_DIR = File.join(FIXTURE_ROOT, "force-app/main/default")
  EXPECTED_DIR = File.expand_path("expected", __dir__)

  def fixture_objects
    S::Loader.load(FIXTURE_DIR).to_h { |o| [o.api_name, o] }
  end

  def test_R8_1_fixture_product_stats
    stats = render(fixture_objects.fetch("Product__c")).stats
    assert_equal({ fields: 22, validation_rules: 4, formulas: 3, untranslated: 2 }, stats.to_h)
  end

  def test_R8_1_fixture_output_matches_expected_files
    %w[ja en].each do |lang|
      { "Product__c" => "product.rb", "Order_Item__c" => "order_item.rb", "Account" => "account.rb" }.each do |api, file|
        expected = File.read(File.join(EXPECTED_DIR, lang, file))
        assert_equal expected, render(fixture_objects.fetch(api), lang: lang).source, "#{lang}/#{api}"
      end
    end
  end

  def test_R8_2_rendering_twice_gives_same_output
    fixture_objects.each_value do |o|
      assert_equal render(o).source, render(o).source
      assert_equal render(o).warnings, render(o).warnings
    end
  end

  def test_R8_2_output_is_same_without_namespace_apart_from_module
    o = fixture_objects.fetch("Product__c")
    assert_includes render(o, namespace: nil).source, "\nclass Product\n"
  end

  def test_R8_1_expected_files_are_valid_ruby
    Dir[File.join(EXPECTED_DIR, "*", "*.rb")].each do |path|
      RubyVM::InstructionSequence.compile(File.read(path), path)
    end
    assert_equal 6, Dir[File.join(EXPECTED_DIR, "*", "*.rb")].size
  end

  # ---- 生成物を実際に動かす ----

  def test_R8_3_generated_product_works
    require "active_model"
    require "active_support/core_ext"
    Object.send(:remove_const, :Salesforce) if Object.const_defined?(:Salesforce)
    # rubocop:disable Security/Eval
    eval(render(fixture_objects.fetch("Product__c")).source, TOPLEVEL_BINDING)
    # rubocop:enable Security/Eval
    klass = Object.const_get("Salesforce::Product")

    assert_silent { klass.new.valid? }

    bad = klass.new(price: -1)
    bad.valid?
    assert_includes bad.errors[:price], "価格は 0 以上で入力してください"

    assert_equal 90, klass.new(price: 100, discount_rate: 0.1).discounted_price
    assert_nil klass.new.discounted_price
    assert_equal "https://example.com", klass.new(website: "https://example.com").product_link
    assert_equal ["発売日を入れる場合は販売中にしてください"],
                 klass.new(release_date: Date.today, is_active: false).tap(&:valid?).errors[:base]
  ensure
    Object.send(:remove_const, :Salesforce) if Object.const_defined?(:Salesforce)
  end
end
