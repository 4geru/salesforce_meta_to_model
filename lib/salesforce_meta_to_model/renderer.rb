# frozen_string_literal: true

require_relative "definitions"
require_relative "naming"
require_relative "type_map"
require_relative "formula"

module SalesforceMetaToModel
  # Salesforce オブジェクト 1 つ分の中間表現から、ActiveModel 形式の model の Ruby ソースを作る。
  module Renderer
    Stats  = Struct.new(:fields, :validation_rules, :formulas, :untranslated, keyword_init: true)
    Result = Struct.new(:source, :stats, :warnings, keyword_init: true)

    REFERENCE_TYPES = %w[Lookup MasterDetail].freeze

    module_function

    def render(object_def, namespace: "Salesforce", lang: nil)
      return SalesforceMetaToModel.with_lang(lang) { render(object_def, namespace: namespace) } if lang

      ctx = Context.new(object_def)
      sections = [
        field_section(ctx), validation_section(ctx), rule_section(ctx), formula_section(ctx)
      ].reject(&:empty?)

      body = ["include ActiveModel::Model", "include ActiveModel::Attributes"]
      sections.each { |lines| body << "" << lines }
      body = body.flatten

      Result.new(source: assemble(object_def, namespace, body), stats: ctx.stats, warnings: ctx.warnings)
    end

    # 1 つのオブジェクトの名前と数式の変換結果をまとめて持つ。
    class Context
      attr_reader :object_def, :warnings, :stats

      def initialize(object_def)
        @object_def = object_def
        @warnings = []
        @plain = object_def.fields.reject(&:formula)
        @formulas = object_def.fields.select(&:formula)
        @rules = object_def.validation_rules
        decide_names
        @translations = {}
        translate_all
        @stats = Stats.new(fields: @plain.size, validation_rules: @rules.size, formulas: @formulas.size,
                           untranslated: count_untranslated)
      end

      attr_reader :plain, :formulas, :rules

      def attr_name(field)
        @names.fetch(field.api_name)
      end

      def translation(key)
        @translations[key]
      end

      def active?(rule)
        rule.active != false
      end

      # XML に定義の無い項目名（出現順・重複なし）
      def missing_refs
        @missing_refs ||= begin
          refs = []
          @formulas.each { |f| refs.concat(refs_of(f)) }
          @rules.each { |r| refs.concat(refs_of(r)) if active?(r) }
          refs.uniq(&:downcase).reject { |ref| @known.key?(ref.downcase) }
        end
      end

      def method_name_for_rule(rule)
        name = Naming.method_name(rule.api_name)
        taken = @taken_names
        name += "_rule" if taken.include?(name)
        name += "_rule" while taken.include?(name)
        taken << name
        name
      end

      def name_for
        lambda do |api|
          @known[api.downcase] || Renderer.missing_attr_name(api)
        end
      end

      private

      def refs_of(item)
        t = @translations[item]
        t.is_a?(Formula::Translation) ? t.field_refs : []
      end

      def decide_names
        fields = object_def.fields
        raw = fields.map { |f| Naming.attribute_name(f.api_name, reference: REFERENCE_TYPES.include?(f.type)) }
        unique, collided = Naming.dedupe(raw)
        collided.each { |n| @warnings << SalesforceMetaToModel.t(:duplicate_attribute, object_name: object_def.api_name, name: n) }
        @names = {}
        fields.each_with_index { |f, i| @names[f.api_name] = unique[i] }
        @known = fields.to_h { |f| [f.api_name.downcase, @names[f.api_name]] }
        @taken_names = unique.dup
      end

      def translate_all
        @formulas.each { |f| @translations[f] = Formula.translate(f.formula, name_for: name_for) }
        @rules.each { |r| @translations[r] = Formula.translate(r.formula, name_for: name_for) if active?(r) }
      end

      def count_untranslated
        @translations.values.count { |t| t.is_a?(Formula::Untranslatable) }
      end
    end

    def missing_attr_name(api)
      Naming.attribute_name(api, reference: api.end_with?("Id") && api != "Id")
    end

    # ---- 項目 ----

    def field_section(ctx)
      rows = ctx.plain.map do |field|
        attr = TypeMap.attribute(field)
        code = "attribute :#{ctx.attr_name(field)}"
        code += ", :#{attr.type}" if attr.type
        code += ", default: #{attr.default}" if attr.default
        comment = label_text(field.api_name, field.label)
        comment += " / #{attr.comment}" if attr.comment
        [code, comment]
      end
      ctx.missing_refs.each do |ref|
        rows << ["attribute :#{missing_attr_name(ref)}", "#{ref} / #{SalesforceMetaToModel.t(:referenced_by_formula)}"]
      end
      return [] if rows.empty?

      width = rows.map { |code, _| code.length }.max + 2
      [SalesforceMetaToModel.t(:section_fields)] + rows.map { |code, comment| "#{code.ljust(width)}# #{comment}" }
    end

    # ---- 制約 ----

    def validation_section(ctx)
      lines = []
      ctx.plain.each do |field|
        v = TypeMap.validations(field)
        name = ctx.attr_name(field)
        unless v.options.empty?
          lines << "validates :#{name}, " + v.options.map { |k, val| "#{k}: #{val}" }.join(", ")
        end
        v.comments.each { |c| lines << "# #{name}: #{c}" }
      end
      lines.empty? ? [] : [SalesforceMetaToModel.t(:section_validations)] + lines
    end

    # ---- 入力規則 ----

    def rule_section(ctx)
      return [] if ctx.rules.empty?

      blocks = ctx.rules.map { |rule| rule_block(ctx, rule) }
      [SalesforceMetaToModel.t(:section_rules)] + blocks.each_with_index.flat_map { |b, i| i.zero? ? b : [""] + b }
    end

    def rule_block(ctx, rule)
      head = "# #{rule.api_name}"
      head += ": #{one_line(rule.description)}" if rule.description && !one_line(rule.description).empty?
      error_line = "#   #{SalesforceMetaToModel.t(:rule_error, message: one_line(rule.error_message))}"

      unless ctx.active?(rule)
        return ["#{head}#{SalesforceMetaToModel.t(:rule_inactive)}"] + formula_comment(rule.formula) + [error_line]
      end

      t = ctx.translation(rule)
      if t.is_a?(Formula::Untranslatable)
        return ["#{head}#{SalesforceMetaToModel.t(:rule_unsupported, items: t.reasons.join(', '))}"] + formula_comment(rule.formula) +
               [error_line, SalesforceMetaToModel.t(:todo_line)]
      end

      method = ctx.method_name_for_rule(rule)
      lines = [head] + formula_comment(rule.formula)
      lines << "#   #{SalesforceMetaToModel.t(:nil_guard_note)}" unless t.nil_guard_refs.empty?
      lines << "validate :#{method}" << "" << "def #{method}"
      lines.concat(nil_guard(ctx, t))
      target = rule.error_display_field ? ":#{ctx.name_for.call(rule.error_display_field)}" : ":base"
      message = quote(rule.error_message.to_s)
      if t.ruby.include?("\n")
        lines << "  invalid =" << indent(t.ruby.lines.map(&:chomp), 4)
        lines << "  errors.add(#{target}, #{message}) if invalid"
      else
        lines << "  errors.add(#{target}, #{message}) if #{t.ruby}"
      end
      lines << "end"
      lines.flatten
    end

    # ---- 数式項目 ----

    def formula_section(ctx)
      return [] if ctx.formulas.empty?

      blocks = ctx.formulas.map { |field| formula_block(ctx, field) }
      [SalesforceMetaToModel.t(:section_formulas)] + blocks.each_with_index.flat_map { |b, i| i.zero? ? b : [""] + b }
    end

    def formula_block(ctx, field)
      head = "# #{label_text(field.api_name, field.label)}: #{field.type}"
      t = ctx.translation(field)
      if t.is_a?(Formula::Untranslatable)
        return ["#{head}#{SalesforceMetaToModel.t(:rule_unsupported, items: t.reasons.join(', '))}"] + formula_comment(field.formula) +
               [SalesforceMetaToModel.t(:todo_line)]
      end

      lines = [head] + formula_comment(field.formula)
      t.notes.each { |n| lines << "#   #{n}" }
      lines << "#   #{SalesforceMetaToModel.t(:nil_guard_note)}" unless t.nil_guard_refs.empty?
      lines << "def #{ctx.attr_name(field)}"
      lines.concat(nil_guard(ctx, t))
      lines.concat(indent(t.ruby.lines.map(&:chomp), 2))
      lines << "end"
      lines
    end

    # ---- 共通 ----

    def nil_guard(ctx, translation)
      return [] if translation.nil_guard_refs.empty?

      names = translation.nil_guard_refs.map { |ref| ctx.name_for.call(ref) }
      ["  return if #{names.map { |n| "#{n}.nil?" }.join(' || ')}", ""]
    end

    def formula_comment(source)
      lines = source.to_s.gsub("\t", "  ").lines.map(&:rstrip).reject { |l| l.strip.empty? }
      # 1 行目は XML のタグの直後から始まるので、字下げの基準は 2 行目以降でとる
      base = lines.drop(1).map { |l| l[/\A */].size }.min || 0
      lines.each_with_index.map { |l, i| "#   #{i.zero? ? l.lstrip : (l[base..] || l.lstrip)}" }
    end

    def label_text(api_name, label)
      label.nil? ? api_name : SalesforceMetaToModel.t(:label_with, api_name: api_name, label: one_line(label))
    end

    def one_line(text)
      text.to_s.gsub(/\s*[\r\n]+\s*/, " ").strip
    end

    def indent(lines, n)
      lines.map { |l| l.empty? ? l : (" " * n) + l }
    end

    # String#inspect は実行環境の文字コードで結果が変わるので、自前で二重引用符の文字列にする。
    def quote(text)
      escaped = text.gsub(/[\\"\n\r\t]|#(?=[{$@])/) do |c|
        { "\n" => "\\n", "\r" => "\\r", "\t" => "\\t" }.fetch(c) { "\\#{c}" }
      end
      "\"#{escaped}\""
    end

    def assemble(object_def, namespace, body)
      modules = namespace.to_s.split("::").reject(&:empty?)
      class_lines = ["class #{Naming.class_name(object_def.api_name)}"] + indent(body, 2) + ["end"]
      wrapped = modules.reverse.inject(class_lines) do |inner, name|
        ["module #{name}"] + indent(inner, 2) + ["end"]
      end
      object_label = label_text(object_def.api_name, object_def.label)
      header = [
        "# frozen_string_literal: true",
        "#",
        "# #{SalesforceMetaToModel.t(:header_generated)}",
        "# #{SalesforceMetaToModel.t(:header_object, label: object_label)}",
        ""
      ]
      "#{(header + wrapped).join("\n")}\n"
    end

    private_class_method :field_section, :validation_section, :rule_section, :rule_block, :formula_section,
                         :formula_block, :nil_guard, :formula_comment, :label_text, :one_line, :indent,
                         :quote, :assemble
  end
end
