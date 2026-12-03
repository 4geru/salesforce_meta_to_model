# frozen_string_literal: true

module SalesforceMetaToModel
  module Formula
    # 数式 AST のノード。
    module Nodes
      NumberLit = Struct.new(:value)
      StringLit = Struct.new(:value)
      BoolLit   = Struct.new(:value)
      NullLit   = Struct.new(:dummy)
      FieldRef  = Struct.new(:name)
      Call      = Struct.new(:name, :args)
      Binary    = Struct.new(:op, :left, :right)
      Unary     = Struct.new(:op, :operand)
    end
  end
end
