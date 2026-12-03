# frozen_string_literal: true

require "test_helper"
require "salesforce_meta_to_model/formula/parser"

class FormulaParserTest < Minitest::Test
  N = SalesforceMetaToModel::Formula::Nodes
  Parser = SalesforceMetaToModel::Formula::Parser
  FSyntaxError = SalesforceMetaToModel::Formula::SyntaxError

  def parse(src)
    Parser.parse(src)
  end

  def num(v) = N::NumberLit.new(v)
  def str(v) = N::StringLit.new(v)
  def ref(v) = N::FieldRef.new(v)
  def bin(op, l, r) = N::Binary.new(op, l, r)
  def call(name, *args) = N::Call.new(name, args)

  # --- リテラル ---
  def test_R5_1_number_literals
    assert_equal num("100"), parse("100")
    assert_equal num("0.5"), parse("0.5")
  end

  def test_R5_1_string_literals
    assert_equal str("abc"), parse('"abc"')
    assert_equal str("日本語"), parse("'日本語'")
    assert_equal str(""), parse('""')
  end

  def test_R5_1_bool_case_insensitive
    assert_equal N::BoolLit.new(true), parse("TRUE")
    assert_equal N::BoolLit.new(true), parse("true")
    assert_equal N::BoolLit.new(true), parse("True")
    assert_equal N::BoolLit.new(false), parse("FALSE")
    assert_equal N::BoolLit.new(false), parse("false")
  end

  def test_R5_1_null_case_insensitive
    assert_instance_of N::NullLit, parse("NULL")
    assert_instance_of N::NullLit, parse("null")
  end

  def test_R5_1_field_refs_keep_spelling
    assert_equal ref("Price__c"), parse("Price__c")
    assert_equal ref("Account.Name"), parse("Account.Name")
    assert_equal ref("$User.Id"), parse("$User.Id")
    assert_equal ref("$Setup.Foo__c.Bar__c"), parse("$Setup.Foo__c.Bar__c")
    assert_equal ref("Account.Owner.Name"), parse("Account.Owner.Name")
  end

  # --- 関数 ---
  def test_R5_1_call_no_args
    assert_equal call("TODAY"), parse("TODAY()")
  end

  def test_R5_1_call_multiple_args
    assert_equal call("IF", ref("a"), num("1"), num("2")), parse("IF(a, 1, 2)")
  end

  def test_R5_1_call_nested
    expected = call("IF", call("AND", ref("a"), ref("b")), num("1"), num("2"))
    assert_equal expected, parse("IF(AND(a, b), 1, 2)")
  end

  def test_R5_1_call_name_upcased
    assert_equal call("IF", ref("a"), num("1"), num("2")), parse("if(a, 1, 2)")
    assert_equal call("TODAY"), parse("Today()")
  end

  def test_R5_1_call_with_space_before_paren
    assert_equal call("TODAY"), parse("TODAY ()")
  end

  def test_R5_1_call_args_are_expressions
    assert_equal call("F", bin("+", num("1"), num("2")), bin("&", ref("a"), str("x"))), parse('F(1 + 2, a & "x")')
  end

  # --- 優先順位 ---
  def test_R5_1_precedence_mul_over_add
    assert_equal bin("+", num("1"), bin("*", num("2"), num("3"))), parse("1 + 2 * 3")
  end

  def test_R5_1_precedence_and_over_or
    assert_equal bin("||", ref("a"), bin("&&", ref("b"), ref("c"))), parse("a || b && c")
  end

  def test_R5_1_precedence_equality_over_and
    expected = bin("&&", bin("==", ref("a"), ref("b")), bin("==", ref("c"), ref("d")))
    assert_equal expected, parse("a = b && c = d")
  end

  def test_R5_1_precedence_concat_over_equality
    assert_equal bin("==", bin("&", ref("a"), ref("b")), ref("c")), parse("a & b = c")
  end

  def test_R5_1_precedence_additive_over_compare
    assert_equal bin("<", ref("a"), bin("+", ref("b"), num("1"))), parse("a < b + 1")
  end

  def test_R5_1_precedence_compare_over_equality
    assert_equal bin("==", bin("<", ref("a"), ref("b")), bin(">", ref("c"), ref("d"))), parse("a < b = c > d")
  end

  def test_R5_1_precedence_power_over_mul
    assert_equal bin("*", num("2"), bin("^", num("3"), num("2"))), parse("2 * 3 ^ 2")
  end

  def test_R5_1_unary_minus_binds_tighter_than_power
    assert_equal bin("^", N::Unary.new("-", ref("a")), num("2")), parse("-a ^ 2")
  end

  def test_R5_1_not_binds_tighter_than_or
    assert_equal bin("||", N::Unary.new("!", ref("a")), ref("b")), parse("!a || b")
  end

  def test_R5_1_parens_override
    assert_equal bin("*", bin("+", num("1"), num("2")), num("3")), parse("(1 + 2) * 3")
  end

  def test_R5_1_operator_normalization
    assert_equal bin("==", ref("a"), ref("b")), parse("a = b")
    assert_equal bin("==", ref("a"), ref("b")), parse("a == b")
    assert_equal bin("!=", ref("a"), ref("b")), parse("a <> b")
    assert_equal bin("!=", ref("a"), ref("b")), parse("a != b")
  end

  def test_R5_1_all_binary_ops_parse
    %w[|| && == != < <= > >= & + - * / ^].each do |op|
      assert_equal bin(op, ref("a"), ref("b")), parse("a #{op} b"), op
    end
  end

  def test_R5_1_unary_on_literal_and_call
    assert_equal N::Unary.new("-", num("1")), parse("-1")
    assert_equal N::Unary.new("!", call("ISBLANK", ref("a"))), parse("!ISBLANK(a)")
  end

  def test_R5_1_unary_does_not_nest
    # 文法は unary := ("!" | "-")? primary なので "--a" や "!!a" は構文エラー
    assert_raises(FSyntaxError) { parse("--a") }
    assert_raises(FSyntaxError) { parse("!!a") }
  end

  def test_R5_1_binary_minus_then_unary
    assert_equal bin("-", ref("a"), N::Unary.new("-", ref("b"))), parse("a - -b")
  end

  # --- 左結合 ---
  def test_R5_1_left_assoc_minus
    assert_equal bin("-", bin("-", ref("a"), ref("b")), ref("c")), parse("a - b - c")
  end

  def test_R5_1_left_assoc_div
    assert_equal bin("/", bin("/", ref("a"), ref("b")), ref("c")), parse("a / b / c")
  end

  def test_R5_1_left_assoc_concat
    assert_equal bin("&", bin("&", ref("a"), ref("b")), ref("c")), parse("a & b & c")
  end

  def test_R5_1_left_assoc_power
    assert_equal bin("^", bin("^", num("2"), num("3")), num("2")), parse("2 ^ 3 ^ 2")
  end

  # --- 実物の式 ---
  def test_R5_1_real_hyperlink
    expected = call("HYPERLINK", ref("URL__c"), str("記事を開く"), str("_blank"))
    assert_equal expected, parse('HYPERLINK(URL__c, "記事を開く", "_blank")')
  end

  def test_R5_1_real_multiline_case
    src = <<~'FORMULA'
      HYPERLINK(
        CASE(Platform__c,
          "qiita", "https://qiita.com/" & Platform_Username__c,
          "zenn",  "https://zenn.dev/"  & Platform_Username__c,
          ""
        ),
        "プロフィールを開く",
        "_blank"
      )
    FORMULA
    expected = call(
      "HYPERLINK",
      call("CASE", ref("Platform__c"),
           str("qiita"), bin("&", str("https://qiita.com/"), ref("Platform_Username__c")),
           str("zenn"), bin("&", str("https://zenn.dev/"), ref("Platform_Username__c")),
           str("")),
      str("プロフィールを開く"),
      str("_blank")
    )
    assert_equal expected, parse(src)
  end

  def test_R5_1_real_validation_rule
    expected = call("AND", call("NOT", call("ISBLANK", ref("End_Date__c"))),
                    bin("<", ref("End_Date__c"), ref("Start_Date__c")))
    assert_equal expected, parse("AND(NOT(ISBLANK(End_Date__c)), End_Date__c < Start_Date__c)")
  end

  def test_R5_1_real_owner_compare
    assert_equal bin("!=", ref("OwnerId"), ref("$User.Id")), parse("OwnerId <> $User.Id")
  end

  def test_R5_1_comments_in_formula
    assert_equal bin("+", num("1"), num("2")), parse("1 /* one */ + /* two */ 2")
  end

  def test_R5_1_deep_parens
    assert_equal num("1"), parse("(((1)))")
  end

  # --- エラー ---
  def test_R5_3_unclosed_paren_raises
    assert_raises(FSyntaxError) { parse("(1 + 2") }
    assert_raises(FSyntaxError) { parse("IF(a, b, c") }
  end

  def test_R5_3_extra_close_paren_raises
    assert_raises(FSyntaxError) { parse("1 + 2)") }
  end

  def test_R5_3_consecutive_operators_raise
    assert_raises(FSyntaxError) { parse("a + * b") }
  end

  def test_R5_3_trailing_operator_raises
    assert_raises(FSyntaxError) { parse("a +") }
  end

  def test_R5_3_empty_formula_raises
    assert_raises(FSyntaxError) { parse("") }
    assert_raises(FSyntaxError) { parse("  \n\t ") }
    assert_raises(FSyntaxError) { parse("/* only comment */") }
  end

  def test_R5_3_nil_raises_syntax_error
    assert_raises(FSyntaxError) { parse(nil) }
  end

  def test_R5_3_leftover_tokens_raise
    assert_raises(FSyntaxError) { parse("a b") }
    assert_raises(FSyntaxError) { parse("1 2") }
  end

  def test_R5_3_trailing_comma_in_args_raises
    assert_raises(FSyntaxError) { parse("IF(a, b,)") }
  end

  def test_R5_3_leading_comma_in_args_raises
    assert_raises(FSyntaxError) { parse("IF(, a)") }
  end

  def test_R5_3_empty_parens_not_an_expression
    assert_raises(FSyntaxError) { parse("()") }
  end

  def test_R5_3_missing_comma_raises
    assert_raises(FSyntaxError) { parse("IF(a b)") }
  end

  def test_R5_3_comma_outside_call_raises
    assert_raises(FSyntaxError) { parse("a, b") }
  end

  def test_R5_3_lexer_errors_propagate
    assert_raises(FSyntaxError) { parse('"abc') }
    assert_raises(FSyntaxError) { parse("a @ b") }
  end

  def test_R5_3_error_message_has_position
    err = assert_raises(FSyntaxError) { parse("a b") }
    assert_match(/2/, err.message)
  end
end
