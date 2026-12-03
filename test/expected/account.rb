# frozen_string_literal: true
#
# このファイルは salesforce_meta_to_model が生成しました。手で編集しないでください。
# Salesforce オブジェクト: Account

module Salesforce
  class Account
    include ActiveModel::Model
    include ActiveModel::Attributes

    # == 項目 ==
    attribute :rank, :string  # Rank__c（ランク）

    # == 制約 ==
    validates :rank, inclusion: { in: %w[A B C] }, allow_blank: true
  end
end
