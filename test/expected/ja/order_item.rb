# frozen_string_literal: true
#
# このファイルは salesforce_meta_to_model が生成しました。手で編集しないでください。
# Salesforce オブジェクト: Order_Item__c（注文明細）

module Salesforce
  class OrderItem
    include ActiveModel::Model
    include ActiveModel::Attributes

    # == 項目 ==
    attribute :note, :string        # Note__c（備考）
    attribute :product_id, :string  # Product__c（商品） / Product__c を参照
    attribute :quantity, :integer   # Quantity__c（数量）

    # == 制約 ==
    validates :note, length: { maximum: 255 }
    validates :product_id, presence: true
    validates :quantity, presence: true, numericality: { only_integer: true }
    # quantity: 整数部 18 桁・小数部 0 桁

    # == 入力規則 ==
    # Quantity_Positive: 数量は 1 以上
    #   Quantity__c <= 0
    #   ※ Salesforce の「空白を 0 として扱う」設定とは挙動が異なります
    validate :quantity_positive

    def quantity_positive
      return if quantity.nil?

      errors.add(:quantity, "数量は 1 以上で入力してください") if quantity <= 0
    end
  end
end
