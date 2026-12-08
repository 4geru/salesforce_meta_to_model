# frozen_string_literal: true

require "test_helper"
require "yaml"

class I18nTest < Minitest::Test
  S = SalesforceMetaToModel

  def test_default_is_en
    assert_equal "en", S::DEFAULT_LANG
    assert_equal "en", I18n.locale.to_s
    assert_equal %w[en ja], S::LANGS
  end

  def test_with_lang_switches_only_inside_block_and_returns_block_value
    result = S.with_lang("ja") do
      assert_equal "ja", I18n.locale.to_s
      :value
    end
    assert_equal :value, result
    assert_equal "en", I18n.locale.to_s
  end

  def test_with_lang_restores_on_exception
    assert_raises(RuntimeError) { S.with_lang("ja") { raise "boom" } }
    assert_equal "en", I18n.locale.to_s
  end

  def test_with_lang_restores_the_previous_language_not_the_default
    S.with_lang("ja") do
      S.with_lang("en") { assert_equal "en", I18n.locale.to_s }
      assert_equal "ja", I18n.locale.to_s
    end
  end

  def test_with_lang_rejects_unknown_language_and_keeps_current
    error = assert_raises(S::Error) { S.with_lang("fr") { flunk } }
    assert_equal "unsupported language: fr (available: en, ja)", error.message
    assert_equal "en", I18n.locale.to_s
  end

  def test_with_lang_accepts_a_symbol
    S.with_lang(:ja) { assert_equal "ja", I18n.locale.to_s }
  end

  def test_t_returns_sentence_in_current_language
    assert_equal "# TODO: port this by hand", S.t(:todo_line)
    S.with_lang("ja") { assert_equal "# TODO: 手で移植する", S.t(:todo_line) }
  end

  def test_t_replaces_params
    assert_equal "references Category__c", S.t(:references, name: "Category__c")
    S.with_lang("ja") { assert_equal "Category__c を参照", S.t(:references, name: "Category__c") }
  end

  def test_t_does_not_expand_placeholders_inside_values
    assert_equal "references %{x}", S.t(:references, name: "%{x}")
  end

  def test_t_raises_i18n_error_for_unknown_key
    assert_raises(I18n::MissingTranslationData) { S.t(:no_such_key) }
  end

  def test_t_raises_i18n_error_for_missing_param
    assert_raises(I18n::MissingInterpolationArgument) { S.t(:references) }
  end

  def test_summary_total_with_count_param_is_not_pluralized
    assert_equal "Total: 3 objects / 1 untranslated formulas", S.t(:summary_total, count: "3", untranslated: 1)
    assert_equal "Total: 1 objects / 0 untranslated formulas", S.t(:summary_total, count: 1, untranslated: 0)
  end

  def test_with_lang_restores_i18n_locale_and_never_changes_default_locale
    locale = I18n.locale
    default_locale = I18n.default_locale
    available = I18n.available_locales.dup
    S.with_lang("ja") do
      S.t(:todo_line)
      assert_equal :ja, I18n.locale
      assert_equal default_locale, I18n.default_locale
    end
    assert_raises(RuntimeError) { S.with_lang("ja") { raise "boom" } }
    assert_equal locale, I18n.locale
    assert_equal default_locale, I18n.default_locale
    assert_equal available, I18n.available_locales
  end

  def test_yaml_is_added_to_load_path_only_once
    original = $VERBOSE
    $VERBOSE = nil # silence constant redefinition warnings from the reload
    load File.expand_path("../lib/salesforce_meta_to_model.rb", __dir__)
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

  def test_t_falls_back_to_default_lang_for_a_locale_without_wording
    previous = I18n.available_locales
    I18n.available_locales = previous + [:fr]
    I18n.with_locale(:fr) { assert_equal "# TODO: port this by hand", S.t(:todo_line) }
  ensure
    I18n.available_locales = previous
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
