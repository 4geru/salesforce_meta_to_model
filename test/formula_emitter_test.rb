# frozen_string_literal: true

require "test_helper"
require "salesforce_meta_to_model/formula"
require "active_support"
require "active_support/core_ext"

class FormulaEmitterTest < Minitest::Test

  def setup
    SalesforceMetaToModel::Messages.lang = "ja"
  end

  def teardown
    SalesforceMetaToModel::Messages.lang = SalesforceMetaToModel::Messages::DEFAULT
  end
  F = SalesforceMetaToModel::Formula

  def translate(src, **opts)
    F.translate(src, **opts)
  end

  # 訳せることを確かめて ruby 文字列を返す
  def ruby(src, **opts)
    t = translate(src, **opts)
    assert_instance_of F::Translation, t, "訳せるはず: #{src} => #{t.inspect}"
    t.ruby
  end

  # 訳した ruby を、属性を持つオブジェクト上で評価する（4.7）
  def evaluate(src, **attrs)
    code = ruby(src)
    # メンバーなしの Struct.new は Ruby 3.2 では ArgumentError になる
    obj = attrs.empty? ? Object.new : Struct.new(*attrs.keys).new(*attrs.values)
    obj.instance_eval(code)
  end

  def reasons(src)
    t = translate(src)
    assert_instance_of F::Untranslatable, t, "訳せないはず: #{src} => #{t.inspect}"
    t.reasons
  end

  # --- R5.1 リテラル・参照 ---

  def test_R5_1_number_literals
    assert_equal "42", ruby("42")
    assert_equal "0.5", ruby(".5")
    assert_equal "3.14", ruby("3.14")
  end

  def test_R5_1_boolean_and_null_literals
    assert_equal "true", ruby("TRUE")
    assert_equal "false", ruby("false")
    assert_equal "nil", ruby("NULL")
  end

  def test_R5_1_field_reference
    assert_equal "price", ruby("Price__c")
  end

  def test_R5_1_name_for_changes_attribute_name
    t = translate("Author__c & Price__c", name_for: ->(n) { n == "Author__c" ? "author_id" : "x_#{n}" })
    assert_equal "author_id.to_s + x_Price__c.to_s", t.ruby
  end

  # --- R5.1 文字列リテラルの安全性 ---

  def test_R5_1_string_literal_plain_and_japanese
    assert_equal '"abc"', ruby('"abc"')
    assert_equal '"記事を開く"', ruby('"記事を開く"')
  end

  def test_R5_1_string_literal_quote_interpolation_backslash
    [%q("a\"b"), '"#{x}"', '"a\\\\b"', %q('it\'s')].each do |src|
      code = ruby(src)
      value = eval(code) # rubocop:disable Security/Eval
      parsed = SalesforceMetaToModel::Formula::Parser.parse(src).value
      assert_equal parsed, value, "往復で同じ文字列になるはず: #{src}"
    end
  end

  def test_R5_1_string_interpolation_not_executed
    assert_equal '#{1 + 1}', evaluate('"#{1 + 1}"')
  end

  # --- R5.1 演算子 1 つ 1 テスト ---

  def test_R5_1_operator_eq_single
    assert_equal "price == 1", ruby("Price__c = 1")
  end

  def test_R5_1_operator_eq_double
    assert_equal "price == 1", ruby("Price__c == 1")
  end

  def test_R5_1_operator_ne_angle
    assert_equal "price != 1", ruby("Price__c <> 1")
  end

  def test_R5_1_operator_ne_bang
    assert_equal "price != 1", ruby("Price__c != 1")
  end

  def test_R5_1_operator_lt
    assert_equal "price < 1", ruby("Price__c < 1")
  end

  def test_R5_1_operator_le
    assert_equal "price <= 1", ruby("Price__c <= 1")
  end

  def test_R5_1_operator_gt
    assert_equal "price > 1", ruby("Price__c > 1")
  end

  def test_R5_1_operator_ge
    assert_equal "price >= 1", ruby("Price__c >= 1")
  end

  def test_R5_1_operator_plus
    assert_equal "price + qty", ruby("Price__c + Qty__c")
  end

  def test_R5_1_operator_minus
    assert_equal "price - qty", ruby("Price__c - Qty__c")
  end

  def test_R5_1_operator_multiply
    assert_equal "price * qty", ruby("Price__c * Qty__c")
  end

  def test_R5_1_operator_divide_uses_fdiv
    assert_equal "price.fdiv(qty)", ruby("Price__c / Qty__c")
    assert_equal "(price + 1).fdiv(qty)", ruby("(Price__c + 1) / Qty__c")
  end

  def test_R5_1_operator_power
    assert_equal "price ** 2", ruby("Price__c ^ 2")
  end

  def test_R5_1_operator_ampersand_concat
    assert_equal "price.to_s + qty.to_s", ruby("Price__c & Qty__c")
    assert_equal '"x" + qty.to_s', ruby('"x" & Qty__c')
  end

  def test_R5_1_operator_ampersand_chain_is_flat
    assert_equal 'price.to_s + "-" + qty.to_s + "!"', ruby('Price__c & "-" & Qty__c & "!"')
  end

  def test_R5_1_operator_plus_with_string_literal_is_concat
    assert_equal 'price.to_s + "円"', ruby('Price__c + "円"')
    assert_equal '"No." + qty.to_s', ruby('"No." + Qty__c')
  end

  def test_R5_1_operator_and
    assert_equal "price && qty", ruby("Price__c && Qty__c")
  end

  def test_R5_1_operator_or
    assert_equal "price || qty", ruby("Price__c || Qty__c")
  end

  def test_R5_1_operator_not
    assert_equal "!price", ruby("!Price__c")
  end

  def test_R5_1_unary_minus
    assert_equal "-price", ruby("-Price__c")
    assert_equal "-5", ruby("-5")
  end

  def test_R5_1_nested_binary_is_parenthesized_but_not_outermost
    assert_equal "(price + qty) * start", ruby("(Price__c + Qty__c) * Start__c")
    assert_equal "1 + 2 * 3", ruby("1 + 2 * 3")
    assert_equal "(price > 1) == true", ruby("(Price__c > 1) = TRUE")
  end

  # --- R5.1 括弧は必要なときだけ ---

  def test_R5_1_parens_only_when_needed
    assert_equal "price * qty + tax > 100 && stock - 1 >= 0",
                 ruby("Price__c * Qty__c + Tax__c > 100 && Stock__c - 1 >= 0")
    assert_equal "(1 + 2) * 3", ruby("(1 + 2) * 3")
    assert_equal "price * (1 - discount_rate)", ruby("Price__c * (1 - Discount_Rate__c)")
  end

  def test_R5_1_parens_same_precedence_right_child_only
    assert_equal "a - b - c", ruby("A__c - B__c - C__c")
    assert_equal "a - (b - c)", ruby("A__c - (B__c - C__c)")
    assert_equal "a * b * c", ruby("A__c * B__c * C__c")
    assert_equal "a * (b * c)", ruby("A__c * (B__c * C__c)")
  end

  def test_R5_1_parens_power_is_right_associative
    assert_equal "(a ** b) ** c", ruby("A__c ^ B__c ^ C__c")
    assert_equal "a ** b ** c", ruby("A__c ^ (B__c ^ C__c)")
    assert_equal "(-a) ** 2", ruby("-A__c ^ 2")
    assert_equal "a ** 2 * b", ruby("A__c ^ 2 * B__c")
  end

  def test_R5_1_parens_comparison_nesting_always_wrapped
    assert_equal "(a < b) == c", ruby("(A__c < B__c) = C__c")
    assert_equal "(a == b) == c", ruby("(A__c = B__c) = C__c")
    assert_equal "a == (b != c)", ruby("A__c = (B__c <> C__c)")
    assert_equal "(a < b) < c", ruby("(A__c < B__c) < C__c")
  end

  def test_R5_1_parens_logic_precedence
    assert_equal "a || b && c", ruby("A__c || B__c && C__c")
    assert_equal "(a || b) && c", ruby("(A__c || B__c) && C__c")
    assert_equal "!(a && b)", ruby("!(A__c && B__c)")
    assert_equal "!a.blank?", ruby("!ISBLANK(A__c)")
  end

  def test_R5_1_parens_method_receiver
    assert_equal "(a + b).to_s", ruby("TEXT(A__c + B__c)")
    assert_equal "a.abs.to_s", ruby("TEXT(ABS(A__c))")
    assert_equal "[a, b].max.to_s", ruby("TEXT(MAX(A__c, B__c))")
    assert_equal "(c ? a : b).blank?", ruby("ISBLANK(IF(C__c, A__c, B__c))")
    assert_equal "(a && b).blank?", ruby("ISBLANK(AND(A__c, B__c))")
  end

  def test_R5_1_no_outer_parens_for_top_level_function
    assert_equal "!release_date.blank? && is_active == false",
                 ruby("AND(NOT(ISBLANK(Release_Date__c)), Is_Active__c = FALSE)")
    assert_equal "c ? a : b", ruby("IF(C__c, A__c, B__c)")
    assert_equal "x.presence || y", ruby("BLANKVALUE(X__c, Y__c)")
  end

  def test_R5_1_nested_function_parens
    assert_equal "(c ? a : b) + 1", ruby("IF(C__c, A__c, B__c) + 1")
    assert_equal "c ? (d ? 1 : 2) : 3", ruby("IF(C__c, IF(D__c, 1, 2), 3)")
    assert_equal "c ? 1 : (d ? 2 : 3)", ruby("IF(C__c, 1, IF(D__c, 2, 3))")
    assert_equal "(x.presence || y) + 1", ruby("BLANKVALUE(X__c, Y__c) + 1")
    assert_equal "a && b || c", ruby("OR(AND(A__c, B__c), C__c)")
  end

  def test_R5_1_case_nested_is_one_line_with_parens
    assert_equal '(case a when 1 then "x" else "y" end).to_s', ruby('TEXT(CASE(A__c, 1, "x", "y"))')
    assert_equal '"p-" + (case a when 1 then "x" else "y" end).to_s', ruby('"p-" & CASE(A__c, 1, "x", "y")')
  end

  def test_R5_1_case_top_level_inside_hyperlink_is_multiline
    assert_equal %(case a\nwhen 1 then "x"\nelse "y"\nend), ruby('HYPERLINK(CASE(A__c, 1, "x", "y"), "l")')
  end


  # --- R5.1 関数 1 つ 1 テスト ---

  def test_R5_1_function_and
    assert_equal "price && qty", ruby("AND(Price__c, Qty__c)")
    assert_equal "price && qty && start", ruby("AND(Price__c, Qty__c, Start__c)")
    assert_equal "price > 1 && qty < 2", ruby("AND(Price__c > 1, Qty__c < 2)")
    assert_equal "(price || qty) && start", ruby("AND(Price__c || Qty__c, Start__c)")
  end

  def test_R5_1_function_or
    assert_equal "price || qty", ruby("OR(Price__c, Qty__c)")
    assert_equal "price || qty || start", ruby("OR(Price__c, Qty__c, Start__c)")
  end

  def test_R5_1_function_not
    assert_equal "!price", ruby("NOT(Price__c)")
    assert_equal "!(price > 1)", ruby("NOT(Price__c > 1)")
    assert_equal "!price.blank?", ruby("NOT(ISBLANK(Price__c))")
  end

  def test_R5_1_function_if
    assert_equal 'price > 100 ? "高" : "安"', ruby('IF(Price__c > 100, "高", "安")')
  end

  def test_R5_1_function_case_one_pair
    assert_equal %(case platform\nwhen "a" then 1\nelse 0\nend), ruby('CASE(Platform__c, "a", 1, 0)')
  end

  def test_R5_1_function_case_three_pairs
    assert_equal %(case platform\nwhen "a" then 1\nwhen "b" then 2\nwhen "c" then 3\nelse 0\nend),
                 ruby('CASE(Platform__c, "a", 1, "b", 2, "c", 3, 0)')
  end

  def test_R5_1_function_isblank
    assert_equal "price.blank?", ruby("ISBLANK(Price__c)")
    assert_equal "(price + 1).blank?", ruby("ISBLANK(Price__c + 1)")
  end

  def test_R5_1_function_isnull
    assert_equal "price.blank?", ruby("ISNULL(Price__c)")
  end

  def test_R5_1_function_blankvalue
    assert_equal "nick.presence || name", ruby("BLANKVALUE(Nick__c, Name)")
  end

  def test_R5_1_function_ispickval
    assert_equal 'status == "open"', ruby('ISPICKVAL(Status__c, "open")')
  end

  def test_R5_1_function_text
    assert_equal "price.to_s", ruby("TEXT(Price__c)")
  end

  def test_R5_1_function_len
    assert_equal "name.to_s.length", ruby("LEN(Name)")
  end

  def test_R5_1_function_contains
    assert_equal 'name.to_s.include?("x")', ruby('CONTAINS(Name, "x")')
  end

  def test_R5_1_function_begins
    assert_equal 'name.to_s.start_with?("x")', ruby('BEGINS(Name, "x")')
  end

  def test_R5_1_function_abs
    assert_equal "price.abs", ruby("ABS(Price__c)")
    assert_equal "(price - qty).abs", ruby("ABS(Price__c - Qty__c)")
    assert_equal "(-5).abs", ruby("ABS(-5)")
  end

  def test_R5_1_function_round
    assert_equal "price.round(2)", ruby("ROUND(Price__c, 2)")
    assert_equal "(price * 1.1).round(0)", ruby("ROUND(Price__c * 1.1, 0)")
  end

  def test_R5_1_function_min
    assert_equal "[price].min", ruby("MIN(Price__c)")
    assert_equal "[price, qty].min", ruby("MIN(Price__c, Qty__c)")
    assert_equal "[price, qty, start].min", ruby("MIN(Price__c, Qty__c, Start__c)")
  end

  def test_R5_1_function_max
    assert_equal "[price, qty].max", ruby("MAX(Price__c, Qty__c)")
    assert_equal "[price, qty, start].max", ruby("MAX(Price__c, Qty__c, Start__c)")
  end

  def test_R5_1_function_today
    assert_equal "Date.current", ruby("TODAY()")
  end

  def test_R5_1_function_now
    assert_equal "Time.current", ruby("NOW()")
  end

  def test_R5_1_function_hyperlink_two_args
    t = translate('HYPERLINK(URL__c, "記事を開く")')
    assert_equal "url", t.ruby
    assert_equal ['表示文字: "記事を開く"'], t.notes
  end

  def test_R5_1_function_hyperlink_three_args
    t = translate('HYPERLINK(URL__c, "記事を開く", "_blank")')
    assert_equal "url", t.ruby
    assert_equal ['表示文字: "記事を開く"'], t.notes
  end

  def test_R5_1_function_hyperlink_non_literal_label_note
    t = translate("HYPERLINK(URL__c, Name)")
    assert_equal "url", t.ruby
    assert_equal ["表示文字: name"], t.notes
  end

  def test_R5_1_function_names_are_case_insensitive
    assert_equal "price.blank?", ruby("isblank(Price__c)")
  end

  def test_R5_1_notes_empty_without_hyperlink
    assert_equal [], translate("Price__c + 1").notes
  end

  # --- 実物の式 ---

  def test_R5_1_real_formula_hyperlink_url
    t = translate('HYPERLINK(URL__c, "記事を開く", "_blank")')
    assert_equal "url", t.ruby
    assert_equal ["URL__c"], t.field_refs
  end

  REAL_CASE = 'HYPERLINK(CASE(Platform__c, "qiita", "https://qiita.com/" & Platform_Username__c, ' \
              '"zenn", "https://zenn.dev/" & Platform_Username__c, ""), "プロフィールを開く", "_blank")'

  def test_R5_1_real_formula_hyperlink_case
    t = translate(REAL_CASE)
    assert_instance_of F::Translation, t
    assert_equal %(case platform\nwhen "qiita" then "https://qiita.com/" + platform_username.to_s\n) +
                 %(when "zenn" then "https://zenn.dev/" + platform_username.to_s\nelse ""\nend), t.ruby
    assert_equal ['表示文字: "プロフィールを開く"'], t.notes
    assert_equal %w[Platform__c Platform_Username__c], t.field_refs
    assert_equal [], t.nil_guard_refs
  end

  # --- field_refs / nil_guard_refs ---

  def test_R5_1_field_refs_unique_in_order
    t = translate("Qty__c + Price__c * Qty__c + Name")
    assert_equal %w[Qty__c Price__c Name], t.field_refs
  end

  def test_R5_1_field_refs_empty_for_literals
    assert_equal [], translate("1 + 2").field_refs
  end

  def test_R5_1_nil_guard_arithmetic_through_parens
    t = translate("(Price__c - Cost__c) * Qty__c > 0")
    assert_equal %w[Price__c Cost__c Qty__c], t.nil_guard_refs
    assert_equal %w[Price__c Cost__c Qty__c], t.field_refs
  end

  def test_R5_1_nil_guard_comparison_and_isblank
    t = translate("ISBLANK(End__c) || End__c < Start__c")
    assert_equal %w[End__c Start__c], t.nil_guard_refs
  end

  def test_R5_1_nil_guard_each_arithmetic_operator
    ["+", "-", "*", "/", "^"].each do |op|
      t = translate("Price__c #{op} Qty__c")
      assert_equal %w[Price__c Qty__c], t.nil_guard_refs, "演算子 #{op}"
    end
    %w[< <= > >=].each do |op|
      assert_equal %w[Price__c Qty__c], translate("Price__c #{op} Qty__c").nil_guard_refs, "演算子 #{op}"
    end
  end

  def test_R5_1_nil_guard_unary_minus
    assert_equal ["Price__c"], translate("-Price__c").nil_guard_refs
  end

  def test_R5_1_nil_guard_abs_round_min_max
    assert_equal ["Price__c"], translate("ABS(Price__c)").nil_guard_refs
    assert_equal ["Price__c"], translate("ROUND(Price__c, 0)").nil_guard_refs
    assert_equal %w[Price__c Qty__c], translate("MIN(Price__c, Qty__c)").nil_guard_refs
    assert_equal %w[Price__c Qty__c Start__c], translate("MAX(Price__c, Qty__c, Start__c)").nil_guard_refs
  end

  def test_R5_1_nil_guard_excluded_cases
    [
      "ISBLANK(Price__c)", "ISNULL(Price__c)", "BLANKVALUE(Price__c, Qty__c)",
      "Price__c = Qty__c", "Price__c <> Qty__c", "Price__c & Qty__c", 'Price__c + "円"',
      "TEXT(Price__c)", "LEN(Price__c)", 'CONTAINS(Name, "x")', 'BEGINS(Name, "x")',
      'IF(Price__c, Qty__c, Start__c)', 'CASE(Price__c, 1, Qty__c, Start__c)',
      "AND(Price__c, Qty__c)", 'ISPICKVAL(Status__c, "x")'
    ].each do |src|
      t = translate(src)
      assert_instance_of F::Translation, t, src
      assert_equal [], t.nil_guard_refs, src
    end
  end

  def test_R5_1_nil_guard_only_for_arithmetic_part_in_mixed_formula
    t = translate("IF(Price__c > 0, Qty__c, Start__c) + 1")
    assert_equal ["Price__c"], t.nil_guard_refs
    assert_equal %w[Price__c Qty__c Start__c], t.field_refs
  end

  def test_R5_1_nil_guard_nested_inside_function_args
    t = translate("IF(Price__c * 2 > 10, Qty__c, 0)")
    assert_equal ["Price__c"], t.nil_guard_refs
  end

  # --- R5.2 / R5.3 訳せない場合 ---

  def test_R5_2_unknown_function_is_untranslatable
    assert_equal ["VLOOKUP"], reasons("VLOOKUP(Price__c, 1, 2)")
    assert_equal ["VLOOKUP"], reasons("vlookup(Price__c)")
  end

  def test_R5_2_dotted_reference_is_untranslatable
    assert_equal ["Account.Name"], reasons("Account.Name")
  end

  def test_R5_2_dollar_reference_is_untranslatable
    assert_equal ["$User.Id"], reasons("$User.Id")
    assert_equal ["$Profile"], reasons("$Profile")
  end

  def test_R5_2_wrong_argument_count_is_untranslatable
    assert_equal ["IF の引数の数"], reasons("IF(Price__c, 1)")
    assert_equal ["NOT の引数の数"], reasons("NOT(1, 2)")
    assert_equal ["AND の引数の数"], reasons("AND(Price__c)")
    assert_equal ["CASE の引数の数"], reasons('CASE(Price__c, 1, 2)')
    assert_equal ["CASE の引数の数"], reasons('CASE(Price__c, 1, 2, 3, 4)')
    assert_equal ["MIN の引数の数"], reasons("MIN()")
    assert_equal ["TODAY の引数の数"], reasons("TODAY(1)")
    assert_equal ["HYPERLINK の引数の数"], reasons('HYPERLINK("a")')
    assert_equal ["HYPERLINK の引数の数"], reasons('HYPERLINK("a", "b", "c", "d")')
    assert_equal ["ROUND の引数の数"], reasons("ROUND(Price__c)")
  end

  def test_R5_2_collects_multiple_reasons_in_order_without_duplicates
    assert_equal ["VLOOKUP", "Account.Name", "$User.Id", "IF の引数の数"],
                 reasons("VLOOKUP(1) + Account.Name & $User.Id & IF(1) & VLOOKUP(2) & Account.Name")
  end

  def test_R5_2_reasons_found_inside_valid_function
    assert_equal ["Account.Name", "FOO"], reasons("IF(Account.Name = 1, FOO(), 2)")
  end

  def test_R5_3_syntax_error_does_not_raise
    r = reasons("a + * b")
    assert_equal 1, r.length
    assert r.first.start_with?("構文エラー: "), r.first
    assert_equal 1, reasons("IF(1, 2").length
    assert_equal 1, reasons('"abc').length
  end

  def test_R5_3_nil_and_empty_do_not_raise
    assert_equal ["数式が空"], reasons(nil)
    assert_equal ["数式が空"], reasons("")
    assert_equal ["数式が空"], reasons("   \n ")
  end

  def test_R5_3_never_raises_even_if_name_for_fails
    t = translate("Price__c", name_for: ->(_) { raise "boom" })
    assert_instance_of F::Untranslatable, t
    refute_empty t.reasons
  end

  # --- R5.1 評価して確かめる（4.7） ---

  def test_R5_1_eval_if
    assert_equal "高", evaluate('IF(Price__c > 100, "高", "安")', price: 150)
    assert_equal "安", evaluate('IF(Price__c > 100, "高", "安")', price: 100)
  end

  def test_R5_1_eval_precedence
    assert_equal 7, evaluate("1 + 2 * 3")
    assert_equal 9, evaluate("(1 + 2) * 3")
  end

  def test_R5_1_eval_division_is_float
    assert_in_delta 3.5, evaluate("7 / 2")
  end

  def test_R5_1_eval_power_left_associative
    assert_equal 64, evaluate("2 ^ 3 ^ 2")
    assert_equal 512, evaluate("2 ^ (3 ^ 2)")
  end

  def test_R5_1_eval_subtraction_left_associative
    assert_equal 5, evaluate("A__c - B__c - C__c", a: 10, b: 3, c: 2)
    assert_equal 9, evaluate("A__c - (B__c - C__c)", a: 10, b: 3, c: 2)
  end

  def test_R5_1_eval_unary_minus_and_power
    assert_equal 4, evaluate("(-2) ^ 2")
    assert_equal(-4, evaluate("-(2 ^ 2)"))
    assert_equal 8, evaluate("2 - -6")
  end

  def test_R5_1_eval_concat
    assert_equal "A1B", evaluate('"A" & 1 & "B"')
    assert_equal "x-1-", evaluate('A__c & "-" & B__c & "-"', a: "x", b: 1)
    assert_equal "a-1", evaluate('A__c + "-" + B__c', a: "a", b: 1)
    assert_equal "ab", evaluate('A__c & B__c', a: "a", b: "b")
  end

  def test_R5_1_eval_concat_with_nil
    assert_equal "xy", evaluate('A__c & B__c & "y"', a: "x", b: nil)
  end

  def test_R5_1_eval_case_branches_and_else
    src = 'CASE(Platform__c, "qiita", 1, "zenn", 2, 9)'
    assert_equal 1, evaluate(src, platform: "qiita")
    assert_equal 2, evaluate(src, platform: "zenn")
    assert_equal 9, evaluate(src, platform: "other")
    assert_equal 9, evaluate(src, platform: nil)
  end

  def test_R5_1_eval_blankvalue
    assert_equal "太郎", evaluate("BLANKVALUE(Nick__c, Name)", nick: "", name: "太郎")
    assert_equal "たろ", evaluate("BLANKVALUE(Nick__c, Name)", nick: "たろ", name: "太郎")
    assert_equal "太郎", evaluate("BLANKVALUE(Nick__c, Name)", nick: nil, name: "太郎")
  end

  def test_R5_1_eval_and_not_isblank_comparison
    src = "AND(NOT(ISBLANK(End__c)), End__c < Start__c)"
    assert_equal true, evaluate(src, end_: 1, start: 2)
    assert_equal false, evaluate(src, end_: 3, start: 2)
    assert_equal false, evaluate(src, end_: nil, start: 2)
  end

  def test_R5_1_eval_round
    assert_equal 11, evaluate("ROUND(Price__c * 1.1, 0)", price: 10)
    assert_in_delta 3.14, evaluate("ROUND(Price__c, 2)", price: 3.14159)
  end

  def test_R5_1_eval_min_max
    assert_equal 9, evaluate("MAX(A__c, B__c, C__c)", a: 3, b: 9, c: 5)
    assert_equal 3, evaluate("MIN(A__c, B__c, C__c)", a: 3, b: 9, c: 5)
  end

  def test_R5_1_eval_real_hyperlink_case_zenn
    code = ruby(REAL_CASE)
    obj = Struct.new(:platform, :platform_username).new("zenn", "4geru")
    assert_equal "https://zenn.dev/4geru", obj.instance_eval(code)
    obj.platform = "qiita"
    assert_equal "https://qiita.com/4geru", obj.instance_eval(code)
    obj.platform = "x"
    assert_equal "", obj.instance_eval(code)
  end

  def test_R5_1_eval_logic_precedence
    assert_equal true, evaluate("TRUE || FALSE && FALSE")
    assert_equal false, evaluate("(TRUE || FALSE) && FALSE")
    assert_equal true, evaluate("AND(TRUE || FALSE, TRUE)")
    assert_equal false, evaluate("!TRUE || FALSE")
  end

  def test_R5_1_eval_ispickval_text_len_contains_begins
    assert_equal true, evaluate('ISPICKVAL(Status__c, "open")', status: "open")
    assert_equal "5", evaluate("TEXT(Qty__c)", qty: 5)
    assert_equal 3, evaluate("LEN(Name)", name: "abc")
    assert_equal true, evaluate('CONTAINS(Name, "b")', name: "abc")
    assert_equal true, evaluate('BEGINS(Name, "a")', name: "abc")
    assert_equal false, evaluate('BEGINS(Name, "b")', name: "abc")
  end

  def test_R5_1_eval_today_now_and_abs
    assert_equal Date.current, evaluate("TODAY()")
    assert_kind_of Time, evaluate("NOW()")
    assert_equal 5, evaluate("ABS(A__c - B__c)", a: 3, b: 8)
    assert_equal 5, evaluate("ABS(-5)")
  end

  def test_R5_1_eval_paren_elision_keeps_value
    assert_equal 9, evaluate("A__c - (B__c - C__c)", a: 10, b: 3, c: 2)
    assert_equal 5, evaluate("A__c - B__c - C__c", a: 10, b: 3, c: 2)
    assert_in_delta 0.5, evaluate("A__c / (B__c * C__c)", a: 6, b: 3, c: 4)
    assert_in_delta 2.0, evaluate("A__c / B__c / C__c", a: 24, b: 3, c: 4)
    assert_equal 20, evaluate("(A__c + B__c) * C__c", a: 1, b: 3, c: 5)
    assert_equal 16, evaluate("A__c + B__c * C__c", a: 1, b: 3, c: 5)
    assert_equal 64, evaluate("2 ^ 3 ^ 2")
    assert_equal 4, evaluate("-A__c ^ 2", a: 2)
  end

  def test_R5_1_eval_paren_elision_logic
    assert_equal false, evaluate("!(A__c && B__c)", a: true, b: true)
    assert_equal true, evaluate("!(A__c && B__c)", a: true, b: false)
    assert_equal true, evaluate("A__c || B__c && C__c", a: true, b: false, c: false)
    assert_equal false, evaluate("(A__c || B__c) && C__c", a: true, b: false, c: false)
    assert_equal true, evaluate("A__c > B__c && B__c >= 0 || C__c", a: 2, b: 1, c: false)
    assert_equal false, evaluate("(A__c < B__c) = C__c", a: 2, b: 1, c: true)
    assert_equal true, evaluate("(A__c = B__c) = C__c", a: 1, b: 1, c: true)
    assert_equal true, evaluate("A__c = (B__c <> C__c)", a: true, b: 1, c: 2)
  end

  def test_R5_1_eval_paren_elision_functions
    assert_equal "ab", evaluate('TEXT(A__c & B__c)', a: "a", b: "b")
    assert_equal 4, evaluate("LEN(A__c & B__c)", a: "ab", b: "cd")
    assert_equal 3, evaluate("ABS(A__c - B__c)", a: 1, b: 4)
    assert_equal "y", evaluate("IF(IF(A__c, B__c, C__c) > 1, \"y\", \"n\")", a: true, b: 2, c: 0)
    assert_equal 2, evaluate("BLANKVALUE(A__c, B__c) + 1", a: "", b: 1)
    assert_equal "no", evaluate('IF(A__c, IF(B__c, "yes", "no"), "x")', a: true, b: false)
    assert_equal "z", evaluate('IF(A__c, "x", IF(B__c, "y", "z"))', a: false, b: false)
    assert_equal "b!", evaluate('TEXT(CASE(A__c, 1, "a", "b")) & "!"', a: 2)
  end


  def test_R5_1_eval_comparison_equality_chain
    assert_equal true, evaluate("(Price__c > 1) = TRUE", price: 2)
    assert_equal true, evaluate("Price__c <> 3", price: 2)
  end

  def test_R5_1_eval_nested_if
    src = 'IF(Price__c > 100, "高", IF(Price__c > 50, "中", "安"))'
    assert_equal "高", evaluate(src, price: 101)
    assert_equal "中", evaluate(src, price: 51)
    assert_equal "安", evaluate(src, price: 1)
  end
end
