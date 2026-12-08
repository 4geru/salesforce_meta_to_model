# frozen_string_literal: true

require "i18n"
require_relative "salesforce_meta_to_model/version"

module SalesforceMetaToModel
  class Error < StandardError; end

  LANGS = %w[en ja].freeze
  DEFAULT_LANG = "en"

  # Add our YAML to I18n's load path without touching the host app's locale settings.
  I18n.load_path |= Dir[File.expand_path("salesforce_meta_to_model/locales/*.yml", __dir__)]

  # Look up a user-facing sentence in the current I18n.locale.
  # A locale we have no wording for (for example a host app running in :fr) falls back to DEFAULT_LANG.
  # I18n skips interpolation when no params are given, so a forgotten param would go unnoticed.
  # force_interpolation: true makes it run (unused keys are ignored) and raise MissingInterpolationArgument;
  # raise: true makes an unknown key raise instead of returning "translation missing".
  def self.t(key, **params)
    locale = LANGS.include?(I18n.locale.to_s) ? I18n.locale : DEFAULT_LANG
    I18n.t(key, scope: :salesforce_meta_to_model, locale: locale, raise: true, force_interpolation: true, **params)
  end

  # Switch the language only inside the block (I18n.locale is per-thread and restored afterwards).
  def self.with_lang(lang)
    lang = lang.to_s
    raise Error, t(:unsupported_lang, value: lang, langs: LANGS.join(", ")) unless LANGS.include?(lang)

    I18n.with_locale(lang) { yield }
  end
end

require_relative "salesforce_meta_to_model/definitions"
require_relative "salesforce_meta_to_model/naming"
require_relative "salesforce_meta_to_model/type_map"
require_relative "salesforce_meta_to_model/formula"
require_relative "salesforce_meta_to_model/loader"
require_relative "salesforce_meta_to_model/renderer"
require_relative "salesforce_meta_to_model/cli"
