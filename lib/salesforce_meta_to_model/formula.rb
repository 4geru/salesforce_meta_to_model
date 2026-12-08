# frozen_string_literal: true

require_relative "naming"
require_relative "formula/parser"
require_relative "formula/ruby_emitter"

module SalesforceMetaToModel
  # Salesforce の数式を Ruby の式に訳す入口。
  module Formula
    Translation = Struct.new(:ruby, :field_refs, :nil_guard_refs, :notes, keyword_init: true)
    Untranslatable = Struct.new(:reasons, keyword_init: true)

    # 例外は外へ出さない。訳せなければ Untranslatable を返す。
    def self.translate(source, name_for: ->(api_name) { Naming.attribute_name(api_name) })
      return Untranslatable.new(reasons: [SalesforceMetaToModel.t(:reason_empty)]) if source.nil? || source.to_s.strip.empty?

      ast = Parser.parse(source)
      reasons = RubyEmitter.untranslatable_reasons(ast)
      return Untranslatable.new(reasons: reasons) unless reasons.empty?

      RubyEmitter.new(name_for).translate(ast)
    rescue SyntaxError => e
      Untranslatable.new(reasons: [SalesforceMetaToModel.t(:reason_syntax, detail: e.message)])
    rescue StandardError => e
      Untranslatable.new(reasons: [SalesforceMetaToModel.t(:reason_translate, detail: e.message)])
    end
  end
end
