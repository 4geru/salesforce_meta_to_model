# frozen_string_literal: true

module SalesforceMetaToModel
  # XML から読み取った中身。Loader が作り、Renderer が読む。
  ObjectDef = Struct.new(:api_name, :label, :fields, :validation_rules, keyword_init: true)

  FieldDef = Struct.new(
    :api_name, :label, :type, :required, :length, :precision, :scale,
    :unique, :default, :picklist_values, :restricted, :value_set_name,
    :reference_to, :formula, :description,
    keyword_init: true
  )

  ValidationRuleDef = Struct.new(
    :api_name, :active, :formula, :error_message, :error_display_field, :description,
    keyword_init: true
  )
end
