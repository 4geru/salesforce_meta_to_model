# frozen_string_literal: true

module SalesforceMetaToModel
  # Salesforce の API 参照名を Ruby の名前に変換する。
  module Naming
    SUFFIX = /__(?:c|mdt)\z/
    RESERVED = %w[
      BEGIN END alias and begin break case class def defined? do else elsif end ensure false for if in
      module next nil not or redo rescue retry return self super then true undef unless until when while yield
    ].freeze

    module_function

    def class_name(api_name)
      words(api_name).map { |w| camel_word(w) }.join
    end

    def file_name(api_name)
      "#{snake(api_name)}.rb"
    end

    def attribute_name(api_name, reference: false)
      name = snake(api_name)
      name += "_id" if reference && name != "id" && !name.end_with?("_id")
      avoid_reserved(name)
    end

    def method_name(api_name)
      avoid_reserved(snake(api_name))
    end

    # => [変換後の配列, ぶつかった元の名前の配列]
    def dedupe(names)
      used = {}
      collided = []
      result = names.map do |name|
        unique = name
        if used[unique]
          collided << name
          n = 2
          n += 1 while used["#{name}_#{n}"]
          unique = "#{name}_#{n}"
        end
        used[unique] = true
        unique
      end
      [result, collided]
    end

    def strip(api_name)
      name = api_name.to_s.sub(SUFFIX, "")
      raise ArgumentError, "empty name: #{api_name.inspect}" if name.delete("_").empty?

      name
    end

    def words(api_name)
      strip(api_name).split("_").reject(&:empty?)
    end

    # 全部大文字の語は先頭だけ大文字。それ以外は先頭を大文字にするだけ。
    def camel_word(word)
      word.match?(/\A[A-Z0-9]+\z/) ? word.capitalize : word[0].upcase + word[1..]
    end

    def snake(api_name)
      words(api_name).map do |w|
        w.gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2').gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase
      end.join("_")
    end

    def avoid_reserved(name)
      RESERVED.include?(name) ? "#{name}_" : name
    end

    private_class_method :strip, :words, :camel_word, :snake, :avoid_reserved
  end
end
