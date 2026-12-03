# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "salesforce_meta_to_model/loader"

class LoaderTest < Minitest::Test
  DEFAULT_DIR = File.join(FIXTURE_ROOT, "force-app/main/default")

  def load_all(dir = FIXTURE_ROOT, **opts)
    SalesforceMetaToModel::Loader.load(dir, **opts)
  end

  def object(name)
    @objects ||= load_all
    @objects.find { |o| o.api_name == name }
  end

  def field(obj, name)
    object(obj).fields.find { |f| f.api_name == name }
  end

  def rule(name)
    object("Product__c").validation_rules.find { |r| r.api_name == name }
  end

  def write(root, rel, body)
    path = File.join(root, rel)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  def xml(tag, inner)
    %(<?xml version="1.0" encoding="UTF-8"?>\n<#{tag} xmlns="http://soap.sforce.com/2006/04/metadata">\n#{inner}\n</#{tag}>\n)
  end

  # ---- 全体 ----
  def test_R1_1_finds_all_objects_sorted
    assert_equal %w[Account Order_Item__c Product__c], load_all.map(&:api_name)
  end

  def test_R1_1_counts
    assert_equal [1, 3, 25], load_all.map { |o| o.fields.size }
    assert_equal [0, 1, 4], load_all.map { |o| o.validation_rules.size }
  end

  def test_object_labels
    assert_nil object("Account").label
    assert_equal "商品", object("Product__c").label
  end

  def test_returns_definition_structs
    assert_instance_of SalesforceMetaToModel::ObjectDef, object("Product__c")
    assert_instance_of SalesforceMetaToModel::FieldDef, object("Product__c").fields.first
    assert_instance_of SalesforceMetaToModel::ValidationRuleDef, object("Product__c").validation_rules.first
  end

  # ---- FieldDef ----
  def test_field_text_attributes
    f = field("Product__c", "Code__c")
    assert_equal "Code__c", f.api_name
    assert_equal "商品コード", f.label
    assert_equal "Text", f.type
    assert_equal 80, f.length
    assert_equal true, f.required
    assert_equal true, f.unique
    assert_equal "社内で使う商品コード", f.description
  end

  def test_field_required_unique_default_false
    f = field("Product__c", "Size__c")
    assert_equal false, f.required
    assert_equal false, f.unique
    assert_equal false, field("Product__c", "Is_Active__c").required
  end

  def test_field_nil_when_absent
    f = field("Product__c", "Code__c")
    assert_nil f.precision
    assert_nil f.scale
    assert_nil f.default
    assert_nil f.picklist_values
    assert_nil f.restricted
    assert_nil f.value_set_name
    assert_nil f.reference_to
    assert_nil f.formula
    assert_nil field("Product__c", "Price__c").description
    assert_nil field("Product__c", "Price__c").length
  end

  def test_field_precision_scale
    f = field("Product__c", "Price__c")
    assert_equal 16, f.precision
    assert_equal 2, f.scale
    assert_equal 0, field("Product__c", "Stock__c").scale
  end

  def test_field_default_raw_values
    assert_equal "0", field("Product__c", "Stock__c").default
    assert_equal "TODAY()", field("Product__c", "Release_Date__c").default
    assert_equal "true", field("Product__c", "Is_Active__c").default
  end

  def test_field_picklist_values_restricted_and_default
    f = field("Product__c", "Status__c")
    assert_equal %w[draft published archived], f.picklist_values
    assert_equal true, f.restricted
    assert_equal '"draft"', f.default
    assert_equal "Picklist", f.type
  end

  def test_field_picklist_not_restricted_keeps_xml_order
    f = field("Product__c", "Size__c")
    assert_equal false, f.restricted
    assert_equal %w[S M L], f.picklist_values
    assert_nil f.default
  end

  def test_field_global_value_set_resolved
    f = field("Product__c", "Grade__c")
    assert_equal "Product_Grade", f.value_set_name
    assert_equal %w[gold silver bronze], f.picklist_values
    assert_equal true, f.restricted
    assert_nil f.default
  end

  def test_field_reference_to
    assert_equal "Category__c", field("Product__c", "Category__c").reference_to
    assert_equal "Product__c", field("Order_Item__c", "Product__c").reference_to
  end

  def test_field_formula
    f = field("Product__c", "Discounted_Price__c")
    assert_equal "Price__c * (1 - Discount_Rate__c)", f.formula
    assert_equal "Currency", f.type
  end

  def test_standard_object_field
    f = field("Account", "Rank__c")
    assert_equal %w[A B C], f.picklist_values
  end

  # ---- ValidationRuleDef ----
  def test_validation_rule_attributes
    r = rule("Price_Positive")
    assert_equal "Price_Positive", r.api_name
    assert_equal true, r.active
    assert_equal "Price__c < 0", r.formula
    assert_equal "価格は 0 以上で入力してください", r.error_message
    assert_equal "Price__c", r.error_display_field
    assert_equal "価格は 0 以上", r.description
  end

  def test_R6_3_inactive_rule_has_active_false
    assert_equal false, rule("Old_Stock_Limit").active
    assert_equal true, rule("Price_Positive").active
  end

  def test_validation_rule_error_display_field_nil
    assert_nil rule("Release_Requires_Active").error_display_field
  end

  def test_validation_rule_formula_unescaped
    assert_equal "OwnerId <> $User.Id", rule("Owner_Check").formula
  end

  # ---- 並び順 ----
  def test_R8_2_fields_sorted_by_api_name
    names = object("Product__c").fields.map(&:api_name)
    assert_equal names.sort, names
    names = object("Product__c").validation_rules.map(&:api_name)
    assert_equal %w[Old_Stock_Limit Owner_Check Price_Positive Release_Requires_Active], names
  end

  def test_R8_2_same_result_twice
    assert_equal load_all, load_all
  end

  # ---- only ----
  def test_R1_4_only_one
    assert_equal ["Product__c"], load_all(only: ["Product__c"]).map(&:api_name)
  end

  def test_R1_4_only_two_sorted
    assert_equal %w[Account Product__c], load_all(only: ["Product__c", "Account"]).map(&:api_name)
  end

  def test_R1_5_only_unknown_raises
    e = assert_raises(SalesforceMetaToModel::Error) { load_all(only: ["Nope__c"]) }
    assert_includes e.message, "Nope__c"
  end

  def test_R1_4_only_ignores_unknown_when_others_match
    assert_equal ["Account"], load_all(only: %w[Account Nope__c]).map(&:api_name)
  end

  # ---- エラー ----
  def test_R1_5_missing_dir_raises_with_path
    path = File.join(FIXTURE_ROOT, "no-such-dir")
    e = assert_raises(SalesforceMetaToModel::Error) { load_all(path) }
    assert_includes e.message, path
  end

  def test_R1_5_empty_dir_raises_with_path
    Dir.mktmpdir do |dir|
      e = assert_raises(SalesforceMetaToModel::Error) { load_all(dir) }
      assert_includes e.message, dir
    end
  end

  def test_R1_5_file_as_input_raises
    path = File.join(DEFAULT_DIR, "globalValueSets/Product_Grade.globalValueSet-meta.xml")
    assert_raises(SalesforceMetaToModel::Error) { load_all(path) }
  end

  # ---- 入力ディレクトリの深さ ----
  def test_R1_1_any_depth_finds_same_three
    [FIXTURE_ROOT, File.join(FIXTURE_ROOT, "force-app"), DEFAULT_DIR, File.join(DEFAULT_DIR, "objects")].each do |dir|
      assert_equal %w[Account Order_Item__c Product__c], load_all(dir).map(&:api_name), dir
    end
  end

  def test_objects_dir_itself_has_no_global_value_set
    f = load_all(File.join(DEFAULT_DIR, "objects")).find { |o| o.api_name == "Product__c" }
                                                   .fields.find { |x| x.api_name == "Grade__c" }
    assert_equal "Product_Grade", f.value_set_name
    assert_nil f.picklist_values
  end

  # ---- 一時ディレクトリ ----
  def test_missing_global_value_set_keeps_name_only
    Dir.mktmpdir do |dir|
      write(dir, "objects/A__c/A__c.object-meta.xml", xml("CustomObject", "<label>あ</label>"))
      write(dir, "objects/A__c/fields/G__c.field-meta.xml", xml("CustomField", <<~X))
        <fullName>G__c</fullName><type>Picklist</type>
        <valueSet><restricted>true</restricted><valueSetName>Missing</valueSetName></valueSet>
      X
      f = load_all(dir).first.fields.first
      assert_equal "Missing", f.value_set_name
      assert_nil f.picklist_values
    end
  end

  def test_global_value_set_default_becomes_quoted
    Dir.mktmpdir do |dir|
      write(dir, "globalValueSets/S.globalValueSet-meta.xml", xml("GlobalValueSet", <<~X))
        <customValue><fullName>x</fullName><default>false</default></customValue>
        <customValue><fullName>y</fullName><default>true</default></customValue>
      X
      write(dir, "objects/A__c/fields/G__c.field-meta.xml", xml("CustomField", <<~X))
        <fullName>G__c</fullName><type>Picklist</type>
        <valueSet><valueSetName>S</valueSetName></valueSet>
      X
      f = load_all(dir).first.fields.first
      assert_equal %w[x y], f.picklist_values
      assert_equal '"y"', f.default
    end
  end

  def test_explicit_default_value_beats_picklist_default
    Dir.mktmpdir do |dir|
      write(dir, "objects/A__c/fields/P__c.field-meta.xml", xml("CustomField", <<~X))
        <fullName>P__c</fullName><type>Picklist</type><defaultValue>"b"</defaultValue>
        <valueSet><valueSetDefinition>
          <value><fullName>a</fullName><default>true</default></value>
          <value><fullName>b</fullName><default>false</default></value>
        </valueSetDefinition></valueSet>
      X
      assert_equal '"b"', load_all(dir).first.fields.first.default
    end
  end

  def test_multiline_formula_is_stripped
    Dir.mktmpdir do |dir|
      write(dir, "objects/A__c/fields/F__c.field-meta.xml", xml("CustomField", <<~X))
        <fullName>F__c</fullName><type>Text</type>
            <formula>
                IF(A__c &lt; 1,
                   "a", "b")
            </formula>
      X
      assert_equal %(IF(A__c < 1,\n           "a", "b")), load_all(dir).first.fields.first.formula
    end
  end

  def test_name_falls_back_to_file_name
    Dir.mktmpdir do |dir|
      write(dir, "objects/A__c/fields/NoName__c.field-meta.xml", xml("CustomField", "<type>Text</type>"))
      write(dir, "objects/A__c/validationRules/NoRule.validationRule-meta.xml",
            xml("ValidationRule", "<active>true</active><errorConditionFormula>TRUE</errorConditionFormula><errorMessage>m</errorMessage>"))
      o = load_all(dir).first
      assert_equal "NoName__c", o.fields.first.api_name
      assert_equal "NoRule", o.validation_rules.first.api_name
    end
  end

  def test_rule_without_active_is_false
    Dir.mktmpdir do |dir|
      write(dir, "objects/A__c/validationRules/R.validationRule-meta.xml",
            xml("ValidationRule", "<fullName>R</fullName><errorConditionFormula> X = 1 </errorConditionFormula><errorMessage>m</errorMessage>"))
      r = load_all(dir).first.validation_rules.first
      assert_equal false, r.active
      assert_equal "X = 1", r.formula
      assert_nil r.description
    end
  end

  def test_broken_xml_raises_with_file_path
    Dir.mktmpdir do |dir|
      write(dir, "objects/A__c/fields/Bad__c.field-meta.xml", "<CustomField><fullName>Bad__c</CustomField")
      e = assert_raises(SalesforceMetaToModel::Error) { load_all(dir) }
      assert_includes e.message, "Bad__c.field-meta.xml"
    end
  end

  def test_object_with_only_meta_has_zero_fields
    Dir.mktmpdir do |dir|
      write(dir, "objects/A__c/A__c.object-meta.xml", xml("CustomObject", "<label>空</label>"))
      o = load_all(dir).first
      assert_equal "空", o.label
      assert_equal [], o.fields
      assert_equal [], o.validation_rules
    end
  end

  def test_folder_without_meta_fields_or_rules_is_skipped
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "objects/Empty__c/other"))
      write(dir, "objects/A__c/A__c.object-meta.xml", xml("CustomObject", "<label>a</label>"))
      assert_equal ["A__c"], load_all(dir).map(&:api_name)
    end
  end

  def test_non_xml_files_are_ignored
    Dir.mktmpdir do |dir|
      write(dir, "objects/A__c/fields/readme.txt", "x")
      write(dir, "objects/A__c/fields/F__c.field-meta.xml", xml("CustomField", "<fullName>F__c</fullName><type>Text</type>"))
      assert_equal ["F__c"], load_all(dir).first.fields.map(&:api_name)
    end
  end

  def test_picklist_values_with_zero_values_is_empty_array
    Dir.mktmpdir do |dir|
      write(dir, "objects/A__c/fields/P__c.field-meta.xml", xml("CustomField", <<~X))
        <fullName>P__c</fullName><type>Picklist</type>
        <valueSet><restricted>false</restricted><valueSetDefinition><sorted>false</sorted></valueSetDefinition></valueSet>
      X
      f = load_all(dir).first.fields.first
      assert_equal [], f.picklist_values
      assert_equal false, f.restricted
    end
  end
end
