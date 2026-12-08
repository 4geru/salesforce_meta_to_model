# frozen_string_literal: true

require "test_helper"
require "yaml"

class MessagesTest < Minitest::Test
  M = SalesforceMetaToModel::Messages

  def teardown
    M.lang = M::DEFAULT
  end

  def test_default_is_en
    assert_equal "en", M::DEFAULT
    assert_equal "en", M.lang
    assert_equal %w[en ja], M::LANGS
  end

  def test_lang_setter_switches_language
    M.lang = "ja"
    assert_equal "ja", M.lang
    M.lang = "en"
    assert_equal "en", M.lang
  end

  def test_lang_setter_rejects_unknown_language
    assert_raises(SalesforceMetaToModel::Error) { M.lang = "fr" }
    assert_equal "en", M.lang
  end

  def test_with_switches_only_inside_block_and_returns_block_value
    result = M.with("ja") do
      assert_equal "ja", M.lang
      :value
    end
    assert_equal :value, result
    assert_equal "en", M.lang
  end

  def test_with_restores_on_exception
    M.lang = "en"
    assert_raises(RuntimeError) { M.with("ja") { raise "boom" } }
    assert_equal "en", M.lang
  end

  def test_with_restores_the_previous_language_not_the_default
    M.lang = "ja"
    M.with("en") { assert_equal "en", M.lang }
    assert_equal "ja", M.lang
  end

  def test_with_rejects_unknown_language_and_keeps_current
    assert_raises(SalesforceMetaToModel::Error) { M.with("fr") { flunk } }
    assert_equal "en", M.lang
  end

  def test_t_returns_sentence_in_current_language
    assert_equal "# TODO: port this by hand", M.t(:todo_line)
    M.with("ja") { assert_equal "# TODO: 手で移植する", M.t(:todo_line) }
  end

  def test_t_replaces_params
    assert_equal "references Category__c", M.t(:references, name: "Category__c")
    M.with("ja") { assert_equal "Category__c を参照", M.t(:references, name: "Category__c") }
  end

  def test_t_does_not_expand_placeholders_inside_values
    assert_equal "references %{x}", M.t(:references, name: "%{x}")
  end

  def test_t_raises_i18n_error_for_unknown_key
    assert_raises(I18n::MissingTranslationData) { M.t(:no_such_key) }
  end

  def test_t_raises_i18n_error_for_missing_param
    assert_raises(I18n::MissingInterpolationArgument) { M.t(:references) }
  end

  def test_summary_total_with_count_param_is_not_pluralized
    assert_equal "Total: 3 objects / 1 untranslated formulas", M.t(:summary_total, count: "3", untranslated: 1)
    assert_equal "Total: 1 objects / 0 untranslated formulas", M.t(:summary_total, count: 1, untranslated: 0)
  end

  def test_t_does_not_change_global_i18n_settings
    locale = I18n.locale
    default_locale = I18n.default_locale
    available = I18n.available_locales.dup
    M.t(:todo_line)
    M.with("ja") do
      M.t(:todo_line)
      assert_equal locale, I18n.locale
      assert_equal default_locale, I18n.default_locale
    end
    assert_equal locale, I18n.locale
    assert_equal default_locale, I18n.default_locale
    assert_equal available, I18n.available_locales
  end

  def test_yaml_is_added_to_load_path_only_once
    original = $VERBOSE
    $VERBOSE = nil # silence constant redefinition warnings from the reload
    load File.expand_path("../lib/salesforce_meta_to_model/messages.rb", __dir__)
    $VERBOSE = original
    yml = I18n.load_path.map(&:to_s).grep(%r{salesforce_meta_to_model/locales/en\.yml\z})
    assert_equal 1, yml.size
  end

  def test_en_and_ja_have_exactly_the_same_keys
    assert_equal locale_table("en").keys.sort, locale_table("ja").keys.sort
  end

  def test_en_and_ja_use_the_same_placeholders
    locale_table("en").each do |key, en|
      assert_equal placeholders(en), placeholders(locale_table("ja").fetch(key)), key
    end
  end

  def test_no_placeholder_is_an_i18n_reserved_key
    (locale_table("en").values + locale_table("ja").values).each do |v|
      assert_empty placeholders(v) & I18n::RESERVED_KEYS.map(&:to_s), v
    end
  end

  def test_no_empty_sentences
    (locale_table("en").values + locale_table("ja").values).each { |v| refute_empty v.to_s.strip }
  end

  private

  def locale_table(lang)
    path = File.expand_path("../lib/salesforce_meta_to_model/locales/#{lang}.yml", __dir__)
    YAML.load_file(path).fetch(lang).fetch("salesforce_meta_to_model")
  end

  def placeholders(text)
    text.scan(/%\{(\w+)\}/).flatten.sort
  end
end
