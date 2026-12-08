# frozen_string_literal: true

require "rexml/document"
require "salesforce_meta_to_model/definitions"

module SalesforceMetaToModel
  # SFDX ソース形式の XML を読み、ObjectDef の配列にする。
  module Loader
    module_function

    def load(input_dir, only: nil)
      raise Error, SalesforceMetaToModel.t(:input_dir_not_found, path: input_dir) unless File.directory?(input_dir)

      dirs = object_dirs(input_dir)
      dirs = dirs.select { |d| only.include?(File.basename(d)) } if only
      if dirs.empty?
        filter = only ? SalesforceMetaToModel.t(:objects_filter, only: only.join(", ")) : ""
        raise Error, SalesforceMetaToModel.t(:objects_not_found, path: input_dir, filter: filter)
      end

      dirs.map { |d| read_object(d, input_dir) }.sort_by(&:api_name)
    end

    def object_dirs(input_dir)
      candidates = Dir.glob(File.join(input_dir, "**", "objects", "*")).sort
      candidates += Dir.glob(File.join(input_dir, "*")) if File.basename(File.expand_path(input_dir)) == "objects"
      candidates.uniq.select { |d| File.directory?(d) && object_dir?(d) }
    end

    def object_dir?(dir)
      File.exist?(object_meta_path(dir)) ||
        File.directory?(File.join(dir, "fields")) ||
        File.directory?(File.join(dir, "validationRules"))
    end

    def object_meta_path(dir)
      File.join(dir, "#{File.basename(dir)}.object-meta.xml")
    end

    def read_object(dir, input_dir)
      label = nil
      if File.exist?(object_meta_path(dir))
        label = text(parse(object_meta_path(dir)).root, "label")
      end
      ObjectDef.new(
        api_name: File.basename(dir),
        label: label,
        fields: files(dir, "fields", ".field-meta.xml").map { |f| read_field(f, input_dir) },
        validation_rules: files(dir, "validationRules", ".validationRule-meta.xml").map { |f| read_rule(f) }
      )
    end

    def files(dir, sub, suffix)
      Dir.glob(File.join(dir, sub, "*#{suffix}")).sort.map do |path|
        [File.basename(path, suffix), path]
      end.sort_by(&:first)
    end

    def read_field(entry, input_dir)
      name, path = entry
      root = parse(path).root
      type = text(root, "type")
      value_set = root.elements["valueSet"]
      set_name = value_set && text(value_set, "valueSetName")
      values = nil
      picks = nil
      if value_set
        values, picks = picklist(value_set, set_name, input_dir)
      end
      default = text(root, "defaultValue")
      default ||= %("#{picks.first}") if picks && !picks.empty?

      FieldDef.new(
        api_name: text(root, "fullName") || name,
        label: text(root, "label"),
        type: type,
        required: bool(root, "required"),
        length: int(root, "length"),
        precision: int(root, "precision"),
        scale: int(root, "scale"),
        unique: bool(root, "unique"),
        default: default,
        picklist_values: values,
        restricted: value_set ? bool(value_set, "restricted") : nil,
        value_set_name: set_name,
        reference_to: text(root, "referenceTo"),
        formula: text(root, "formula")&.strip,
        description: text(root, "description")
      )
    end

    # => [値の配列 or nil, default が true の値の配列 or nil]
    def picklist(value_set, set_name, input_dir)
      if set_name
        path = Dir.glob(File.join(input_dir, "**", "globalValueSets", "#{set_name}.globalValueSet-meta.xml")).min
        return [nil, nil] unless path

        collect_values(parse(path).root.get_elements("customValue"))
      elsif (definition = value_set.elements["valueSetDefinition"])
        collect_values(definition.get_elements("value"))
      else
        [nil, nil]
      end
    end

    def collect_values(elements)
      values = elements.map { |e| text(e, "fullName") }.compact
      picks = elements.select { |e| text(e, "default") == "true" }.map { |e| text(e, "fullName") }
      [values, picks]
    end

    def read_rule(entry)
      name, path = entry
      root = parse(path).root
      ValidationRuleDef.new(
        api_name: text(root, "fullName") || name,
        active: bool(root, "active"),
        formula: text(root, "errorConditionFormula")&.strip,
        error_message: text(root, "errorMessage"),
        error_display_field: text(root, "errorDisplayField"),
        description: text(root, "description")
      )
    end

    def parse(path)
      REXML::Document.new(File.read(path, encoding: "UTF-8"))
    rescue REXML::ParseException => e
      raise Error, SalesforceMetaToModel.t(:xml_unreadable, path: path, detail: e.message.lines.first.to_s.strip)
    end

    def text(element, name)
      child = element.elements[name]
      child&.text
    end

    def bool(element, name)
      text(element, name) == "true"
    end

    def int(element, name)
      value = text(element, name)
      value && Integer(value.strip, exception: false)
    end
  end
end
