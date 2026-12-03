# frozen_string_literal: true

require "test_helper"
require "salesforce_meta_to_model/naming"

class NamingTest < Minitest::Test
  N = SalesforceMetaToModel::Naming

  def test_R2_1_class_name_strips_custom_suffix
    assert_equal "ArticleTag", N.class_name("Article_Tag__c")
  end

  def test_R2_1_class_name_strips_mdt_suffix_and_capitalizes_all_caps_word
    assert_equal "LineSettings", N.class_name("LINE_Settings__mdt")
    assert_equal "RssFeedSource", N.class_name("RSS_Feed_Source__c")
  end

  def test_R2_1_class_name_standard_object_unchanged
    assert_equal "Account", N.class_name("Account")
  end

  def test_R2_1_class_name_keeps_namespace_prefix
    assert_equal "NsFoo", N.class_name("ns__Foo__c")
  end

  def test_R2_1_class_name_keeps_camel_case_words
    assert_equal "GeminiTagAnalysis", N.class_name("GeminiTagAnalysis__c")
    assert_equal "GitHubApiSettings", N.class_name("GitHub_API_Settings__mdt")
  end

  def test_R2_1_class_name_edge_cases
    assert_equal "ArticleTag", N.class_name("Article__Tag__c")
    assert_equal "ArticleTag", N.class_name("_Article_Tag_")
    assert_equal "Item2", N.class_name("Item2__c")
    assert_equal "Item2Foo", N.class_name("Item_2_Foo__c")
  end

  def test_R2_1_class_name_rejects_empty
    assert_raises(ArgumentError) { N.class_name("") }
    assert_raises(ArgumentError) { N.class_name("__c") }
  end

  def test_R2_1_file_name
    assert_equal "article_tag.rb", N.file_name("Article_Tag__c")
    assert_equal "gemini_tag_analysis.rb", N.file_name("GeminiTagAnalysis__c")
    assert_equal "line_settings.rb", N.file_name("LINE_Settings__mdt")
  end

  def test_R2_2_attribute_name_snake_case
    assert_equal "annual_revenue", N.attribute_name("Annual_Revenue__c")
    assert_equal "annual_revenue", N.attribute_name("AnnualRevenue")
    assert_equal "url", N.attribute_name("URL__c")
    assert_equal "platform_username", N.attribute_name("Platform_Username__c")
    assert_equal "name", N.attribute_name("Name")
    assert_equal "is_active", N.attribute_name("IsActive")
    assert_equal "html_body", N.attribute_name("HTMLBody__c")
  end

  def test_R2_2_attribute_name_keeps_digits_and_namespace
    assert_equal "address2", N.attribute_name("Address2__c")
    assert_equal "ns_field", N.attribute_name("ns__Field__c")
    assert_equal "field_1_name", N.attribute_name("Field_1_Name__c")
  end

  def test_R2_2_attribute_name_collapses_repeated_underscores
    assert_equal "a_b", N.attribute_name("A__B__c")
    assert_equal "a_b", N.attribute_name("_A_B_")
  end

  def test_R2_2_reference_attribute_gets_id_suffix
    assert_equal "author_id", N.attribute_name("Author__c", reference: true)
    assert_equal "parent_article_id", N.attribute_name("Parent_Article__c", reference: true)
  end

  def test_R2_2_reference_attribute_does_not_double_id
    assert_equal "account_id", N.attribute_name("AccountId", reference: true)
    assert_equal "owner_id", N.attribute_name("OwnerId", reference: true)
  end

  def test_R2_2_reserved_words_get_trailing_underscore
    assert_equal "class_", N.attribute_name("Class__c")
    assert_equal "end_", N.attribute_name("End__c")
    assert_equal "def_", N.method_name("Def")
    assert_equal "class_id", N.attribute_name("Class__c", reference: true)
  end

  def test_R2_2_attribute_name_rejects_empty
    assert_raises(ArgumentError) { N.attribute_name("") }
  end

  def test_R2_2_method_name
    assert_equal "view_count_positive", N.method_name("View_Count_Positive")
    assert_equal "rule_001", N.method_name("Rule_001")
  end

  def test_R2_2_dedupe_appends_suffix_to_later_names
    assert_equal [%w[a b a_2], %w[a]], N.dedupe(%w[a b a])
    assert_equal [%w[a a_2 a_3], %w[a a]], N.dedupe(%w[a a a])
  end

  def test_R2_2_dedupe_without_collision
    assert_equal [%w[a b], []], N.dedupe(%w[a b])
    assert_equal [[], []], N.dedupe([])
  end

  def test_R2_2_dedupe_avoids_existing_suffixed_name
    assert_equal [%w[a a_2 a_2_2], %w[a a_2]], N.dedupe(%w[a a a_2])
  end
end
