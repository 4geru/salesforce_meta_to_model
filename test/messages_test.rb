# frozen_string_literal: true

require "test_helper"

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

  def test_t_raises_key_error_for_unknown_key
    assert_raises(KeyError) { M.t(:no_such_key) }
  end

  def test_t_raises_key_error_for_missing_param
    assert_raises(KeyError) { M.t(:references) }
  end

  def test_en_and_ja_have_exactly_the_same_keys
    assert_equal M::EN.keys.sort, M::JA.keys.sort
  end

  def test_en_and_ja_use_the_same_placeholders
    M::EN.each do |key, en|
      assert_equal en.scan(/%\{(\w+)\}/).flatten.sort, M::JA.fetch(key).scan(/%\{(\w+)\}/).flatten.sort, key.to_s
    end
  end

  def test_no_empty_sentences
    (M::EN.values + M::JA.values).each { |v| refute_empty v }
  end
end
