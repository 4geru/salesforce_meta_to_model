# frozen_string_literal: true

require_relative "nodes"

module SalesforceMetaToModel
  module Formula
    # 数式の AST を Ruby の式（ソース文字列）に変換する。
    class RubyEmitter
      include Nodes

      # code: Ruby ソース / prec: Ruby の演算子優先順位（大きいほど強い。ATOM は括弧不要）
      Out = Struct.new(:code, :prec)

      ATOM = 100
      P_POW = 95
      P_UNARY = 90
      P_MUL = 70
      P_ADD = 60
      P_CMP = 50
      P_EQ = 40
      P_AND = 30
      P_OR = 20
      P_TERNARY = 10
      COMPARING = [P_CMP, P_EQ].freeze

      ARITHMETIC = %w[+ - * / ^].freeze
      COMPARISON = %w[< <= > >=].freeze
      BINARY_PREC = {
        "==" => P_EQ, "!=" => P_EQ, "<" => P_CMP, "<=" => P_CMP, ">" => P_CMP, ">=" => P_CMP,
        "+" => P_ADD, "-" => P_ADD, "*" => P_MUL, "^" => P_POW, "&&" => P_AND, "||" => P_OR
      }.freeze
      RUBY_OP = { "^" => "**" }.freeze

      # 関数名 => 引数の数の範囲
      ARITY = {
        "AND" => 2.., "OR" => 2.., "NOT" => 1..1, "IF" => 3..3, "CASE" => 4..,
        "ISBLANK" => 1..1, "ISNULL" => 1..1, "BLANKVALUE" => 2..2, "ISPICKVAL" => 2..2,
        "TEXT" => 1..1, "LEN" => 1..1, "CONTAINS" => 2..2, "BEGINS" => 2..2,
        "ABS" => 1..1, "ROUND" => 2..2, "MIN" => 1.., "MAX" => 1..,
        "TODAY" => 0..0, "NOW" => 0..0, "HYPERLINK" => 2..3
      }.freeze
      NIL_GUARD_FUNCTIONS = %w[ABS ROUND MIN MAX].freeze

      # 訳せない要素の一覧（重複なし・出現順）。空なら訳せる。
      def self.untranslatable_reasons(ast)
        reasons = []
        each_node(ast) do |node|
          case node
          when FieldRef
            reasons << node.name if node.name.include?(".") || node.name.start_with?("$")
          when Call
            arity = ARITY[node.name]
            if arity.nil?
              reasons << node.name
            elsif !arity.cover?(node.args.length) || (node.name == "CASE" && node.args.length.odd?)
              reasons << SalesforceMetaToModel.t(:reason_arg_count, name: node.name)
            end
          end
        end
        reasons.uniq
      end

      # 前順（出現順）で全ノードを渡す。
      def self.each_node(node, &block)
        block.call(node)
        children(node).each { |c| each_node(c, &block) }
      end

      def self.children(node)
        case node
        when Binary then [node.left, node.right]
        when Unary then [node.operand]
        when Call then node.name == "HYPERLINK" ? node.args.first(2) : node.args
        else []
        end
      end

      def initialize(name_for)
        @name_for = name_for
        @notes = []
      end

      def translate(ast)
        code = emit(ast, top: true).code
        refs = []
        self.class.each_node(ast) { |n| refs << n.name if n.is_a?(FieldRef) }
        refs.uniq!
        guarded = nil_guard_names(ast)
        Translation.new(ruby: code, field_refs: refs, nil_guard_refs: refs & guarded, notes: @notes.uniq)
      end

      private

      # top: 式全体（HYPERLINK の第 1 引数として外へ出るものを含む）か。CASE を複数行にするのに使う
      def emit(node, top: false)
        case node
        when NumberLit then Out.new(number(node.value), ATOM)
        when StringLit then Out.new(node.value.to_s.inspect, ATOM)
        when BoolLit then Out.new(node.value ? "true" : "false", ATOM)
        when NullLit then Out.new("nil", ATOM)
        when FieldRef then Out.new(@name_for.call(node.name).to_s, ATOM)
        when Unary then emit_unary(node)
        when Binary then emit_binary(node)
        when Call then emit_call(node, top)
        else raise ArgumentError, SalesforceMetaToModel.t(:unknown_node, name: node.class)
        end
      end

      def number(value)
        int, frac = value.to_s.split(".", 2)
        int = int.to_s.empty? ? "0" : int.to_i.to_s
        frac ? "#{int}.#{frac}" : int
      end

      # メソッド呼び出しの受け手: 単純な項以外は括弧
      def receiver(node)
        out = emit(node)
        out.prec < ATOM ? "(#{out.code})" : out.code
      end

      # 二項演算の子。親より弱いとき、同じ強さの右側（`**` は左側）、比較どうしの入れ子のときだけ括弧
      def operand(node, parent_prec, side)
        out = emit(node)
        same = out.prec == parent_prec && (parent_prec == P_POW ? side == :left : side == :right)
        needs = out.prec < parent_prec || same || (COMPARING.include?(parent_prec) && COMPARING.include?(out.prec))
        needs ? "(#{out.code})" : out.code
      end

      # 弱い式（min 以下）だけ括弧で囲む。引数列・三項の枝・単項の中身に使う
      def guard(node, min_exclusive)
        out = emit(node)
        out.prec <= min_exclusive ? "(#{out.code})" : out.code
      end

      def emit_unary(node)
        Out.new("#{node.op}#{guard(node.operand, P_UNARY)}", P_UNARY)
      end

      def emit_binary(node)
        return emit_concat(node) if concat?(node)
        return Out.new("#{receiver(node.left)}.fdiv(#{emit(node.right).code})", ATOM) if node.op == "/"

        prec = BINARY_PREC.fetch(node.op)
        Out.new("#{operand(node.left, prec, :left)} #{RUBY_OP.fetch(node.op, node.op)} #{operand(node.right, prec, :right)}", prec)
      end

      def string_lit?(node)
        node.is_a?(StringLit)
      end

      # `&`、または文字列リテラルを含む `+`（その連鎖）は文字列結合
      def concat?(node)
        return false unless node.is_a?(Binary)
        return true if node.op == "&"

        node.op == "+" && (string_lit?(node.left) || string_lit?(node.right) || concat?(node.left) || concat?(node.right))
      end

      def concat_parts(node)
        return [node] unless concat?(node)

        concat_parts(node.left) + concat_parts(node.right)
      end

      def emit_concat(node)
        parts = concat_parts(node).map do |part|
          string_lit?(part) ? emit(part).code : "#{receiver(part)}.to_s"
        end
        Out.new(parts.join(" + "), P_ADD)
      end

      def emit_call(node, top)
        args = node.args
        case node.name
        when "AND" then Out.new(args.map { |a| guard(a, P_AND - 1) }.join(" && "), P_AND)
        when "OR" then Out.new(args.map { |a| guard(a, P_OR - 1) }.join(" || "), P_OR)
        when "NOT" then Out.new("!#{guard(args[0], P_UNARY)}", P_UNARY)
        when "IF" then emit_if(args)
        when "CASE" then emit_case(args, top)
        when "ISBLANK", "ISNULL" then method_call(args[0], "blank?")
        when "BLANKVALUE" then Out.new("#{receiver(args[0])}.presence || #{guard(args[1], P_OR - 1)}", P_OR)
        when "ISPICKVAL" then Out.new("#{operand(args[0], P_EQ, :left)} == #{operand(args[1], P_EQ, :right)}", P_EQ)
        when "TEXT" then method_call(args[0], "to_s")
        when "LEN" then method_call(args[0], "to_s.length")
        when "CONTAINS" then method_call(args[0], "to_s.include?(#{emit(args[1]).code})")
        when "BEGINS" then method_call(args[0], "to_s.start_with?(#{emit(args[1]).code})")
        when "ABS" then method_call(args[0], "abs")
        when "ROUND" then method_call(args[0], "round(#{emit(args[1]).code})")
        when "MIN" then Out.new("[#{args.map { |a| emit(a).code }.join(', ')}].min", ATOM)
        when "MAX" then Out.new("[#{args.map { |a| emit(a).code }.join(', ')}].max", ATOM)
        when "TODAY" then Out.new("Date.current", ATOM)
        when "NOW" then Out.new("Time.current", ATOM)
        when "HYPERLINK" then emit_hyperlink(args, top)
        end
      end

      def method_call(recv, call)
        Out.new("#{receiver(recv)}.#{call}", ATOM)
      end

      # 三項は入れ子では常に括弧（どの枝でも、三項が入ったら括弧）
      def emit_if(args)
        cond, a, b = args.map { |x| guard(x, P_TERNARY) }
        Out.new("#{cond} ? #{a} : #{b}", P_TERNARY)
      end

      def emit_case(args, top)
        subject, *rest = args
        else_node = rest.pop
        clauses = rest.each_slice(2).map do |value, result|
          "when #{guard(value, P_TERNARY)} then #{guard(result, P_TERNARY)}"
        end
        head = "case #{guard(subject, P_TERNARY)}"
        tail = "else #{guard(else_node, P_TERNARY)}"
        return Out.new([head, *clauses, tail, "end"].join("\n"), ATOM) if top

        Out.new("(#{head} #{clauses.join(' ')} #{tail} end)", ATOM)
      end

      # URL の式だけを残し、表示文字は notes に残す
      def emit_hyperlink(args, top)
        @notes << SalesforceMetaToModel.t(:note_link_text, text: emit(args[1]).code)
        emit(args[0], top: top)
      end

      # 参照名のうち、nil だと例外になる使われ方をしたもの
      def nil_guard_names(ast)
        names = []
        self.class.each_node(ast) do |node|
          operands =
            case node
            when Binary then guard_binary?(node) ? [node.left, node.right] : []
            when Unary then node.op == "-" ? [node.operand] : []
            when Call then NIL_GUARD_FUNCTIONS.include?(node.name) ? node.args : []
            else []
            end
          operands.each { |o| names << o.name if o.is_a?(FieldRef) }
        end
        names.uniq
      end

      def guard_binary?(node)
        return false if concat?(node)

        ARITHMETIC.include?(node.op) || COMPARISON.include?(node.op)
      end
    end
  end
end
