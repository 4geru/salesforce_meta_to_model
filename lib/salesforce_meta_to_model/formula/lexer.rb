# frozen_string_literal: true

module SalesforceMetaToModel
  module Formula
    class SyntaxError < StandardError; end

    Token = Struct.new(:type, :value, :pos)

    # Salesforce 数式の字句解析。
    class Lexer
      OPERATORS = %w[&& || == <> != <= >= + - * / ^ & ! = < >].freeze
      ESCAPES = { "n" => "\n", '"' => '"', "'" => "'", "\\" => "\\" }.freeze
      IDENT = /[$A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*/
      NUMBER = /\d+(?:\.\d+)?|\.\d+/

      def initialize(source)
        @src = source.to_s
      end

      def tokens
        @tokens ||= scan
      end

      private

      def scan
        out = []
        i = 0
        n = @src.length
        while i < n
          c = @src[i]
          if c.match?(/\s/)
            i += 1
          elsif @src[i, 2] == "/*"
            close = @src.index("*/", i + 2)
            raise SyntaxError, SalesforceMetaToModel.t(:lex_unclosed_comment, pos: i) unless close

            i = close + 2
          elsif c == '"' || c == "'"
            value, i2 = read_string(i)
            out << Token.new(:string, value, i)
            i = i2
          elsif (m = match_at(NUMBER, i))
            out << Token.new(:number, m, i)
            i += m.length
          elsif (m = match_at(IDENT, i))
            out << Token.new(:ident, m, i)
            i += m.length
          elsif c == "("
            out << Token.new(:lparen, c, i)
            i += 1
          elsif c == ")"
            out << Token.new(:rparen, c, i)
            i += 1
          elsif c == ","
            out << Token.new(:comma, c, i)
            i += 1
          elsif (op = OPERATORS.find { |o| @src[i, o.length] == o })
            out << Token.new(:op, op, i)
            i += op.length
          else
            raise SyntaxError, SalesforceMetaToModel.t(:lex_unknown_char, char: c.inspect, pos: i)
          end
        end
        out << Token.new(:eof, nil, n)
      end

      def match_at(re, i)
        m = re.match(@src, i)
        m && m.begin(0) == i ? m[0] : nil
      end

      def read_string(start)
        quote = @src[start]
        i = start + 1
        buf = +""
        while i < @src.length
          c = @src[i]
          if c == "\\"
            nxt = @src[i + 1]
            raise SyntaxError, SalesforceMetaToModel.t(:lex_unclosed_string, pos: start) if nxt.nil?

            buf << ESCAPES.fetch(nxt, "\\#{nxt}")
            i += 2
          elsif c == quote
            return [buf, i + 1]
          else
            buf << c
            i += 1
          end
        end
        raise SyntaxError, SalesforceMetaToModel.t(:lex_unclosed_string, pos: start)
      end
    end
  end
end
