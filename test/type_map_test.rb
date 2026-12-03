# frozen_string_literal: true

require "test_helper"
require "salesforce_meta_to_model/type_map"
require "active_model"
require "uri"

class TypeMapTest < Minitest::Test

  def setup
    SalesforceMetaToModel::Messages.lang = "ja"
  end

  def teardown
    SalesforceMetaToModel::Messages.lang = SalesforceMetaToModel::Messages::DEFAULT
  end
  TM = SalesforceMetaToModel::TypeMap
  FD = SalesforceMetaToModel::FieldDef

  def field(type, **kw)
    FD.new(api_name: "F__c", type: type, **kw)
  end

  def attr(type, **kw)
    TM.attribute(field(type, **kw))
  end

  def vals(type, **kw)
    TM.validations(field(type, **kw))
  end

  def opts(type, **kw)
    vals(type, **kw).options
  end

  # ---- R3.1 型 ----

  %w[Text TextArea LongTextArea Html Email Phone Url Picklist AutoNumber].each do |t|
    define_method("test_R3_1_#{t.downcase}_is_string") do
      a = attr(t)
      assert_equal :string, a.type
      assert_nil a.default
      assert_nil a.comment
    end
  end

  def test_R3_1_number_scale_zero_is_integer
    assert_equal :integer, attr("Number", scale: 0).type
  end

  def test_R3_1_number_scale_nil_is_integer
    assert_equal :integer, attr("Number").type
  end

  def test_R3_1_number_scale_two_is_decimal
    assert_equal :decimal, attr("Number", scale: 2).type
  end

  def test_R3_1_currency_is_decimal
    assert_equal :decimal, attr("Currency", scale: 2).type
  end

  def test_R3_1_percent_is_decimal
    assert_equal :decimal, attr("Percent", scale: 0).type
  end

  def test_R3_1_checkbox_is_boolean
    assert_equal :boolean, attr("Checkbox").type
  end

  def test_R3_1_date_is_date
    assert_equal :date, attr("Date").type
  end

  def test_R3_1_datetime_is_datetime
    assert_equal :datetime, attr("DateTime").type
  end

  def test_R3_1_time_is_time
    assert_equal :time, attr("Time").type
  end

  def test_R3_1_multiselect_has_no_type_and_array_default
    a = attr("MultiselectPicklist")
    assert_nil a.type
    assert_equal "-> { [] }", a.default
    assert_equal "Salesforce 上は ; 区切りの文字列", a.comment
  end

  def test_R3_1_multiselect_ignores_xml_default
    assert_equal "-> { [] }", attr("MultiselectPicklist", default: "'a'").default
  end

  def test_R3_1_lookup_is_string_with_reference_comment
    a = attr("Lookup", reference_to: "Account")
    assert_equal :string, a.type
    assert_equal "Account を参照", a.comment
  end

  def test_R3_1_master_detail_is_string_with_reference_comment
    a = attr("MasterDetail", reference_to: "Order__c")
    assert_equal :string, a.type
    assert_equal "Order__c を参照", a.comment
  end

  def test_R3_1_lookup_without_reference_has_no_comment
    assert_nil attr("Lookup").comment
  end

  # ---- R3.3 未知の型 ----

  def test_R3_3_unknown_type_is_string_with_original_type_comment
    a = attr("Location")
    assert_equal :string, a.type
    assert_equal "元の型: Location", a.comment
  end

  # ---- R3.2 default ----

  def test_R3_2_numeric_defaults_pass_through
    assert_equal "0", attr("Number", default: "0").default
    assert_equal "-1", attr("Number", default: "-1").default
    assert_equal "1.5", attr("Number", scale: 1, default: "1.5").default
  end

  def test_R3_2_boolean_default_lowercased
    assert_equal "false", attr("Checkbox", default: "false").default
    assert_equal "true", attr("Checkbox", default: "TRUE").default
    assert_equal "false", attr("Checkbox", default: "False").default
  end

  def test_R3_2_quoted_string_double_and_single
    assert_equal "\"draft\"", attr("Text", default: "\"draft\"").default
    assert_equal "\"draft\"", attr("Text", default: "'draft'").default
  end

  def test_R3_2_quoted_string_with_interpolation_is_not_evaluated
    d = attr("Text", default: "\"a\#{1+1}\"").default
    assert_equal "a\#{1+1}", eval(d) # rubocop:disable Security/Eval
    assert_equal "a\#{1+1}", d.inspect.then { eval(d) }
  end

  def test_R3_2_quoted_string_with_quotes_inside
    d = attr("Text", default: "'it\"s'").default
    assert_equal "it\"s", eval(d) # rubocop:disable Security/Eval
  end

  def test_R3_2_formula_default_becomes_comment
    a = attr("Date", default: "TODAY()")
    assert_nil a.default
    assert_equal "既定値（数式）: TODAY()", a.comment
  end

  def test_R3_2_formula_comment_joined_with_other_comment
    a = attr("Lookup", reference_to: "Account", default: "$User.Id")
    assert_nil a.default
    assert_equal "Account を参照 / 既定値（数式）: $User.Id", a.comment
  end

  def test_R3_2_nil_default
    assert_nil attr("Text").default
  end

  def test_R3_2_empty_string_default_is_nil
    assert_nil attr("Text", default: "").default
  end

  # ---- R4.1 presence ----

  def test_R4_1_required_gives_presence
    assert_equal({ presence: "true" }, opts("Text", required: true))
  end

  def test_R4_1_master_detail_gives_presence_even_if_not_required
    assert_equal({ presence: "true" }, opts("MasterDetail", required: false))
  end

  def test_R4_1_checkbox_required_has_no_presence
    assert_empty opts("Checkbox", required: true)
  end

  def test_R4_1_not_required_has_no_presence
    assert_empty opts("Text", required: false)
    assert_empty opts("Text")
  end

  # ---- R4.2 length ----

  def test_R4_2_text_length_maximum
    assert_equal({ length: "{ maximum: 255 }" }, opts("Text", length: 255))
  end

  %w[TextArea LongTextArea Html Email Phone Url].each do |t|
    define_method("test_R4_2_#{t.downcase}_length") do
      assert_equal "{ maximum: 100 }", opts(t, length: 100)[:length]
    end
  end

  def test_R4_2_length_nil_has_no_length
    refute opts("Text").key?(:length)
  end

  def test_R4_2_non_string_type_ignores_length
    refute opts("Picklist", length: 255).key?(:length)
    refute opts("Number", length: 18).key?(:length)
  end

  # ---- R4.3 inclusion ----

  def test_R4_3_restricted_picklist_inclusion
    o = opts("Picklist", restricted: true, picklist_values: %w[draft published])
    assert_equal({ inclusion: "{ in: %w[draft published] }", allow_blank: "true" }, o)
  end

  def test_R4_3_unsafe_values_use_array_literal
    o = opts("Picklist", restricted: true, picklist_values: ["A B", "C"])
    assert_equal "{ in: [\"A B\", \"C\"] }", o[:inclusion]
  end

  def test_R4_3_bracket_and_backslash_values_use_array_literal
    ["a]", "a[", "a\\b"].each do |v|
      o = opts("Picklist", restricted: true, picklist_values: [v, "ok"])
      assert_equal "{ in: #{[v, 'ok'].inspect} }", o[:inclusion], v
    end
  end

  def test_R4_3_not_restricted_has_no_inclusion
    o = opts("Picklist", restricted: false, picklist_values: %w[a b])
    refute o.key?(:inclusion)
  end

  def test_R4_3_restricted_without_values_has_no_inclusion
    assert_empty opts("Picklist", restricted: true, picklist_values: [])
    assert_empty opts("Picklist", restricted: true)
  end

  def test_R4_3_unrestricted_picklist_comment
    c = vals("Picklist", picklist_values: %w[draft published]).comments
    assert_equal ["選択値（制限なし）: draft, published"], c
  end

  def test_R4_3_restricted_picklist_has_no_values_comment
    c = vals("Picklist", restricted: true, picklist_values: %w[a b]).comments
    assert_empty c
  end

  def test_R4_3_multiselect_comment_even_if_restricted
    v = vals("MultiselectPicklist", restricted: true, picklist_values: %w[a b])
    assert_equal ["選択値: a, b"], v.comments
    assert_empty v.options
  end

  # ---- R4.4 unique ----

  def test_R4_4_unique_comment
    assert_equal ["ユニーク（ActiveModel 単体では検証できない）"], vals("Text", unique: true).comments
  end

  def test_R4_4_unique_does_not_add_options
    assert_empty vals("Text", unique: true).options
  end

  def test_R4_4_not_unique_no_comment
    assert_empty vals("Text", unique: false).comments
  end

  # ---- R4.5 numericality ----

  def test_R4_5_integer_number
    o = opts("Number", scale: 0)
    assert_equal({ numericality: "{ only_integer: true }", allow_blank: "true" }, o)
    assert_equal "{ only_integer: true }", opts("Number")[:numericality]
  end

  def test_R4_5_decimal_number
    assert_equal "true", opts("Number", scale: 2)[:numericality]
  end

  def test_R4_5_currency_and_percent
    assert_equal "true", opts("Currency", scale: 2)[:numericality]
    assert_equal "true", opts("Percent", scale: 1)[:numericality]
    assert_equal "{ only_integer: true }", opts("Percent", scale: 0)[:numericality]
  end

  def test_R4_5_precision_comment
    c = vals("Number", precision: 18, scale: 2).comments
    assert_equal ["整数部 16 桁・小数部 2 桁"], c
  end

  def test_R4_5_precision_comment_scale_nil
    assert_equal ["整数部 10 桁・小数部 0 桁"], vals("Number", precision: 10).comments
  end

  def test_R4_5_no_precision_no_comment
    assert_empty vals("Currency", scale: 2).comments
  end

  # ---- R4.6 format ----

  def test_R4_6_email_format
    o = opts("Email")
    assert_equal({ format: "{ with: URI::MailTo::EMAIL_REGEXP }", allow_blank: "true" }, o)
  end

  def test_R4_6_url_format
    o = opts("Url")
    assert_equal "{ with: URI::DEFAULT_PARSER.make_regexp(%w[http https]) }", o[:format]
  end

  # ---- 組み合わせ・順序 ----

  def test_order_required_and_length
    assert_equal %i[presence length], opts("Text", required: true, length: 80).keys
  end

  def test_order_required_restricted_picklist_has_no_allow_blank
    o = opts("Picklist", required: true, restricted: true, picklist_values: %w[a b])
    assert_equal %i[presence inclusion], o.keys
  end

  def test_order_optional_email_with_length
    o = opts("Email", length: 80)
    assert_equal %i[length format allow_blank], o.keys
  end

  def test_order_required_number
    o = opts("Number", required: true, scale: 0)
    assert_equal %i[presence numericality], o.keys
  end

  def test_allow_blank_not_added_for_length_only
    assert_equal %i[length], opts("Text", length: 10).keys
  end

  def test_comments_order_unique_then_precision
    c = vals("Number", unique: true, precision: 5, scale: 0).comments
    assert_equal ["ユニーク（ActiveModel 単体では検証できない）", "整数部 5 桁・小数部 0 桁"], c
  end

  def test_empty_validations_for_plain_text
    v = vals("Text")
    assert_empty v.options
    assert_empty v.comments
  end

  # ---- ActiveModel で実際に動く ----

  def build_model(type, **kw)
    o = opts(type, **kw)
    args = o.map { |k, v| "#{k}: #{v}" }.join(", ")
    Class.new do
      include ActiveModel::Model
      include ActiveModel::Attributes
      def self.name = "Dummy"
      attribute :x, :string
    end.tap { |k| k.class_eval("validates :x, #{args}", __FILE__, __LINE__) }
  end

  def test_activemodel_required_text_with_length
    k = build_model("Text", required: true, length: 5)
    assert k.new(x: "abc").valid?
    refute k.new(x: "").valid?
    refute k.new(x: "abcdef").valid?
  end

  def test_activemodel_restricted_picklist
    k = build_model("Picklist", restricted: true, picklist_values: ["A B", "C"])
    assert k.new(x: "A B").valid?
    assert k.new(x: "").valid?
    refute k.new(x: "Z").valid?
    k2 = build_model("Picklist", restricted: true, picklist_values: %w[draft published])
    assert k2.new(x: "draft").valid?
    refute k2.new(x: "other").valid?
  end

  def test_activemodel_optional_email
    k = build_model("Email", length: 30)
    assert k.new(x: "a@example.com").valid?
    assert k.new(x: "").valid?
    refute k.new(x: "not-an-email").valid?
  end

  def test_activemodel_url_and_integer
    ku = build_model("Url")
    assert ku.new(x: "https://example.com").valid?
    refute ku.new(x: "ftp://example.com").valid?
    kn = build_model("Number", scale: 0)
    assert kn.new(x: "12").valid?
    assert kn.new(x: nil).valid?
    refute kn.new(x: "1.5").valid?
    refute kn.new(x: "abc").valid?
  end
end
