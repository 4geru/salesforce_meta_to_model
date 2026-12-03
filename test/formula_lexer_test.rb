# frozen_string_literal: true

require "test_helper"
require "salesforce_meta_to_model/formula/lexer"

class FormulaLexerTest < Minitest::Test
  Lexer = SalesforceMetaToModel::Formula::Lexer
  FSyntaxError = SalesforceMetaToModel::Formula::SyntaxError

  def lex(src)
    Lexer.new(src).tokens
  end

  def pairs(src)
    lex(src).map { |t| [t.type, t.value] }
  end

  def test_R5_1_ends_with_eof
    assert_equal [[:eof, nil]], pairs("")
    assert_equal :eof, lex("1").last.type
  end

  def test_R5_1_integer_and_decimal
    assert_equal [[:number, "100"], [:eof, nil]], pairs("100")
    assert_equal [[:number, "0.5"], [:eof, nil]], pairs("0.5")
  end

  def test_R5_1_leading_dot_decimal_is_number
    # 決めた挙動: ".5" は数値 ".5"（元の表記のまま）
    assert_equal [[:number, ".5"], [:eof, nil]], pairs(".5")
  end

  def test_R5_1_strings_both_quotes
    assert_equal [[:string, "abc"], [:eof, nil]], pairs('"abc"')
    assert_equal [[:string, "abc"], [:eof, nil]], pairs("'abc'")
  end

  def test_R5_1_string_escapes
    assert_equal "a\"b", lex('"a\\"b"').first.value
    assert_equal "a'b", lex("'a\\'b'").first.value
    assert_equal "a\\b", lex('"a\\\\b"').first.value
    assert_equal "a\nb", lex('"a\\nb"').first.value
  end

  def test_R5_1_string_japanese_and_empty
    assert_equal "記事を開く", lex('"記事を開く"').first.value
    assert_equal "", lex('""').first.value
    assert_equal "", lex("''").first.value
  end

  def test_R5_1_other_quote_inside_string
    assert_equal "it's", lex('"it\'s"').first.value
  end

  def test_R5_1_identifiers
    assert_equal [[:ident, "Price__c"], [:eof, nil]], pairs("Price__c")
    assert_equal [[:ident, "Account.Name"], [:eof, nil]], pairs("Account.Name")
    assert_equal [[:ident, "$User.Id"], [:eof, nil]], pairs("$User.Id")
    assert_equal [[:ident, "$Setup.Foo__c.Bar__c"], [:eof, nil]], pairs("$Setup.Foo__c.Bar__c")
    assert_equal [[:ident, "Account.Owner.Name"], [:eof, nil]], pairs("Account.Owner.Name")
  end

  def test_R5_1_all_operators
    ops = %w[+ - * / ^ & && || ! = == <> != < <= > >=]
    ops.each do |op|
      assert_equal [[:op, op], [:eof, nil]], pairs(op), "op #{op}"
    end
  end

  def test_R5_1_operator_disambiguation
    assert_equal [[:op, "&&"], [:op, "&"], [:eof, nil]], pairs("&& &")
    assert_equal [[:op, "<"], [:op, "="], [:eof, nil]], pairs("< =")
    assert_equal [[:op, "<>"], [:op, ">"], [:eof, nil]], pairs("<>>")
    assert_equal [[:op, "!"], [:op, "="], [:eof, nil]], pairs("! =")
    assert_equal [[:op, "!="], [:op, "!"], [:eof, nil]], pairs("!=!")
    assert_equal [[:op, "=="], [:op, "="], [:eof, nil]], pairs("===")
  end

  def test_R5_1_parens_and_comma
    assert_equal [[:lparen, "("], [:comma, ","], [:rparen, ")"], [:eof, nil]], pairs("(,)")
  end

  def test_R5_1_whitespace_newline_tab_dropped
    assert_equal [[:number, "1"], [:op, "+"], [:number, "2"], [:eof, nil]], pairs(" 1\n\t+\r\n 2 ")
  end

  def test_R5_1_comments_dropped
    assert_equal [[:number, "1"], [:op, "+"], [:number, "2"], [:eof, nil]], pairs("1 /* x */ + /* y */ 2")
    assert_equal [[:number, "1"], [:number, "2"], [:eof, nil]], pairs("1 /* a\nb\nc */ 2")
    assert_equal [[:eof, nil]], pairs("/* only */")
  end

  def test_R5_1_slash_is_division_when_not_comment
    assert_equal [[:number, "1"], [:op, "/"], [:number, "2"], [:eof, nil]], pairs("1/2")
  end

  def test_R5_1_comment_marker_inside_string_is_kept
    assert_equal "a /* b */", lex('"a /* b */"').first.value
  end

  def test_R5_1_token_positions
    toks = lex("ab + 1")
    assert_equal [0, 3, 5], toks.first(3).map(&:pos)
  end

  def test_R5_3_unclosed_string_raises
    assert_raises(FSyntaxError) { lex('"abc') }
    assert_raises(FSyntaxError) { lex("'abc") }
    assert_raises(FSyntaxError) { lex('"abc\\"') }
  end

  def test_R5_3_unclosed_comment_raises
    assert_raises(FSyntaxError) { lex("1 /* abc") }
  end

  def test_R5_3_unknown_chars_raise
    assert_raises(FSyntaxError) { lex("@") }
    assert_raises(FSyntaxError) { lex("a # b") }
    assert_raises(FSyntaxError) { lex("a | b") }
  end

  def test_R5_3_syntax_error_is_standard_error
    assert_operator FSyntaxError, :<, StandardError
  end
end
