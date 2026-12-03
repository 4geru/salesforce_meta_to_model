# frozen_string_literal: true

require_relative "lexer"
require_relative "nodes"

module SalesforceMetaToModel
  module Formula
    # 再帰下降パーサ。文法は design.md「数式（Formula）」参照。
    class Parser
      # 優先順位の低い順。各段は左結合の二項演算子。
      LEVELS = [%w[||], %w[&&], %w[= == <> !=], %w[< <= > >=], %w[&], %w[+ -], %w[* /], %w[^]].freeze
      NORMALIZE = { "=" => "==", "<>" => "!=" }.freeze

      def self.parse(source)
        new(source).parse
      end

      def initialize(source)
        raise SyntaxError, "数式が nil です" if source.nil?

        @tokens = Lexer.new(source).tokens
        @i = 0
      end

      def parse
        raise SyntaxError, "数式が空です" if peek.type == :eof

        node = binary(0)
        error("余分なトークン") unless peek.type == :eof
        node
      end

      private

      def peek
        @tokens[@i]
      end

      def advance
        tok = @tokens[@i]
        @i += 1 unless tok.type == :eof
        tok
      end

      def error(msg)
        tok = peek
        shown = tok.type == :eof ? "式の末尾" : tok.value.inspect
        raise SyntaxError, "#{msg}: #{shown} (位置 #{tok.pos})"
      end

      def op?(ops)
        peek.type == :op && ops.include?(peek.value)
      end

      def binary(level)
        return unary if level == LEVELS.length

        node = binary(level + 1)
        while op?(LEVELS[level])
          op = advance.value
          node = Nodes::Binary.new(NORMALIZE.fetch(op, op), node, binary(level + 1))
        end
        node
      end

      def unary
        if op?(%w[! -])
          op = advance.value
          return Nodes::Unary.new(op, primary)
        end
        primary
      end

      def primary
        tok = peek
        case tok.type
        when :number then advance && Nodes::NumberLit.new(tok.value)
        when :string then advance && Nodes::StringLit.new(tok.value)
        when :ident then identifier
        when :lparen
          advance
          node = binary(0)
          error("閉じ括弧がありません") unless peek.type == :rparen
          advance
          node
        else
          error("式が必要です")
        end
      end

      def identifier
        tok = advance
        return call(tok.value.upcase) if peek.type == :lparen

        case tok.value.upcase
        when "TRUE" then Nodes::BoolLit.new(true)
        when "FALSE" then Nodes::BoolLit.new(false)
        when "NULL" then Nodes::NullLit.new(nil)
        else Nodes::FieldRef.new(tok.value)
        end
      end

      def call(name)
        advance # (
        args = []
        if peek.type != :rparen
          loop do
            args << binary(0)
            break unless peek.type == :comma

            advance
          end
        end
        error("閉じ括弧がありません") unless peek.type == :rparen
        advance
        Nodes::Call.new(name, args)
      end
    end
  end
end
