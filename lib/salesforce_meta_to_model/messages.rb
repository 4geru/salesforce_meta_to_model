# frozen_string_literal: true

require "i18n"

module SalesforceMetaToModel
  # 利用者の目に触れる文を言語ごとにまとめる。文は locales/{en,ja}.yml にあり、`%{name}` の形で値を差し込む。
  # 文を足すときは en.yml と ja.yml の両方に同じキーで入れる（test/messages_test.rb が確かめる）。
  # 言語は I18n.locale ではなくここで持つ（Rails アプリの設定を変えないため）。
  module Messages
    LANGS = %w[en ja].freeze
    DEFAULT = "en"

    LOCALE_DIR = File.expand_path("locales", __dir__)
    SCOPE = :salesforce_meta_to_model

    # Add our YAML to I18n's load path without touching the host app's locale settings.
    LANGS.each do |l|
      file = File.join(LOCALE_DIR, "#{l}.yml")
      I18n.load_path << file unless I18n.load_path.include?(file)
    end

    @lang = DEFAULT

    module_function

    def lang
      @lang
    end

    def lang=(value)
      value = value.to_s
      raise Error, t(:unsupported_lang, value: value, langs: LANGS.join(", ")) unless LANGS.include?(value)

      @lang = value
    end

    # ブロックの間だけ言語を切り替え、終わったら（例外でも）元に戻す。
    def with(lang)
      previous = @lang
      self.lang = lang
      yield
    ensure
      @lang = previous
    end

    def t(key, **params)
      # I18n skips interpolation when no params are given, so a forgotten param would go unnoticed.
      # The extra key forces it to run (unused keys are ignored) and raise MissingInterpolationArgument.
      I18n.t(key, scope: SCOPE, locale: @lang, raise: true, force_interpolation: true, **params)
    end
  end
end
