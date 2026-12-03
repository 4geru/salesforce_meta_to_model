# frozen_string_literal: true

require_relative "salesforce_meta_to_model/version"

module SalesforceMetaToModel
  class Error < StandardError; end
end

require_relative "salesforce_meta_to_model/messages"
require_relative "salesforce_meta_to_model/definitions"
require_relative "salesforce_meta_to_model/naming"
require_relative "salesforce_meta_to_model/type_map"
require_relative "salesforce_meta_to_model/formula"
require_relative "salesforce_meta_to_model/loader"
require_relative "salesforce_meta_to_model/renderer"
require_relative "salesforce_meta_to_model/cli"
