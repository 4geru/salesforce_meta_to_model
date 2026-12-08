# frozen_string_literal: true

require_relative "definitions"

module SalesforceMetaToModel
  # Salesforce の項目定義 1 つから、attribute / validates に書く Ruby ソース断片を作る。
  module TypeMap
    Attribute   = Struct.new(:type, :default, :comment, keyword_init: true)
    Validations = Struct.new(:options, :comments, keyword_init: true)

    SIMPLE_TYPES = {
      "Checkbox" => :boolean, "Date" => :date, "DateTime" => :datetime, "Time" => :time,
      "Currency" => :decimal, "Percent" => :decimal,
      "Lookup" => :string, "MasterDetail" => :string
    }.freeze
    STRING_TYPES = %w[Text TextArea LongTextArea Html Email Phone Url Picklist AutoNumber].freeze
    LENGTH_TYPES = %w[Text TextArea LongTextArea Html Email Phone Url].freeze
    NUMERIC_TYPES = %w[Number Currency Percent].freeze
    UNSAFE_WORD = /[\s\[\]\\()<>{}]/
    NUMBER_DEFAULT = /\A-?\d+(\.\d+)?\z/
    QUOTED_DEFAULT = /\A(["'])(.*)\1\z/m

    module_function

    def attribute(field)
      return multiselect_attribute(field) if field.type == "MultiselectPicklist"

      default, formula_comment = convert_default(field.default)
      Attribute.new(type: attribute_type(field), default: default,
                    comment: join_comments([type_comment(field), formula_comment]))
    end

    def validations(field)
      options = {}
      options[:presence] = "true" if presence?(field)
      options[:length] = "{ maximum: #{field.length} }" if LENGTH_TYPES.include?(field.type) && field.length
      options[:inclusion] = inclusion(field.picklist_values) if restricted_picklist?(field)
      options[:numericality] = integer?(field) ? "{ only_integer: true }" : "true" if NUMERIC_TYPES.include?(field.type)
      options[:format] = "{ with: URI::MailTo::EMAIL_REGEXP }" if field.type == "Email"
      options[:format] = "{ with: URI::DEFAULT_PARSER.make_regexp(%w[http https]) }" if field.type == "Url"
      options[:allow_blank] = "true" if !options.key?(:presence) && (options.keys & %i[inclusion numericality format]).any?
      Validations.new(options: options, comments: validation_comments(field))
    end

    def attribute_type(field)
      return :integer if field.type == "Number" && integer?(field)
      return :decimal if field.type == "Number"
      return :string if STRING_TYPES.include?(field.type)

      SIMPLE_TYPES.fetch(field.type, :string)
    end

    def type_comment(field)
      case field.type
      when "Lookup", "MasterDetail"
        field.reference_to && SalesforceMetaToModel.t(:references, name: field.reference_to)
      when *STRING_TYPES, *SIMPLE_TYPES.keys, "Number"
        nil
      else
        SalesforceMetaToModel.t(:original_type, type: field.type)
      end
    end

    def multiselect_attribute(field)
      Attribute.new(type: nil, default: "-> { [] }", comment: SalesforceMetaToModel.t(:multiselect))
    end

    # => [default のソース断片 or nil, 数式のときのコメント or nil]
    def convert_default(raw)
      return [nil, nil] if raw.nil? || raw.to_s.strip.empty?

      s = raw.to_s.strip
      if s.match?(NUMBER_DEFAULT) then [s, nil]
      elsif s.match?(/\A(true|false)\z/i) then [s.downcase, nil]
      elsif (m = QUOTED_DEFAULT.match(s)) then [m[2].inspect, nil]
      else [nil, SalesforceMetaToModel.t(:default_formula, source: s)]
      end
    end

    def join_comments(list)
      list = list.compact
      list.empty? ? nil : list.join(" / ")
    end

    def integer?(field)
      field.scale.nil? || field.scale.zero?
    end

    def presence?(field)
      field.type != "Checkbox" && (field.required == true || field.type == "MasterDetail")
    end

    def restricted_picklist?(field)
      field.type == "Picklist" && field.restricted == true && !Array(field.picklist_values).empty?
    end

    def inclusion(values)
      literal = values.any? { |v| v.match?(UNSAFE_WORD) || v.empty? } ? values.inspect : "%w[#{values.join(' ')}]"
      "{ in: #{literal} }"
    end

    def validation_comments(field)
      values = Array(field.picklist_values)
      comments = []
      if field.type == "Picklist" && !restricted_picklist?(field) && !values.empty?
        comments << SalesforceMetaToModel.t(:picklist_unrestricted, values: values.join(", "))
      elsif field.type == "MultiselectPicklist" && !values.empty?
        comments << SalesforceMetaToModel.t(:picklist_values, values: values.join(", "))
      end
      comments << SalesforceMetaToModel.t(:unique) if field.unique == true
      if NUMERIC_TYPES.include?(field.type) && field.precision
        scale = field.scale || 0
        comments << SalesforceMetaToModel.t(:digits, integer: field.precision - scale, decimal: scale)
      end
      comments
    end

    private_class_method :attribute_type, :type_comment, :multiselect_attribute, :convert_default,
                         :join_comments, :integer?, :presence?, :restricted_picklist?, :inclusion,
                         :validation_comments
  end
end
