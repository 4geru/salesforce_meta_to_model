# frozen_string_literal: true
#
# このファイルは salesforce_meta_to_model が生成しました。手で編集しないでください。
# Salesforce オブジェクト: Product__c（商品）

module Salesforce
  class Product
    include ActiveModel::Model
    include ActiveModel::Attributes

    # == 項目 ==
    attribute :body, :string                       # Body__c（本文）
    attribute :category_id, :string                # Category__c（カテゴリ） / Category__c を参照
    attribute :code, :string                       # Code__c（商品コード）
    attribute :contact_email, :string              # Contact_Email__c（問い合わせ先）
    attribute :description, :string                # Description__c（説明）
    attribute :discount_rate, :decimal             # Discount_Rate__c（割引率）
    attribute :geo, :string                        # Geo__c（倉庫の位置） / 元の型: Location
    attribute :grade, :string                      # Grade__c（等級）
    attribute :is_active, :boolean, default: true  # Is_Active__c（販売中）
    attribute :open_time, :time                    # Open_Time__c（受付開始時刻）
    attribute :phone, :string                      # Phone__c（電話番号）
    attribute :price, :decimal                     # Price__c（価格）
    attribute :published_at, :datetime             # Published_At__c（公開日時）
    attribute :release_date, :date                 # Release_Date__c（発売日） / 既定値（数式）: TODAY()
    attribute :serial, :string                     # Serial__c（連番）
    attribute :size, :string                       # Size__c（サイズ）
    attribute :status, :string, default: "draft"   # Status__c（状態）
    attribute :stock, :integer, default: 0         # Stock__c（在庫数）
    attribute :summary, :string                    # Summary__c（概要）
    attribute :tags, default: -> { [] }            # Tags__c（タグ） / Salesforce 上は ; 区切りの文字列
    attribute :website, :string                    # Website__c（商品ページ）
    attribute :weight, :decimal                    # Weight__c（重さ）

    # == 制約 ==
    validates :body, length: { maximum: 32768 }
    validates :code, presence: true, length: { maximum: 80 }
    # code: ユニーク（ActiveModel 単体では検証できない）
    validates :contact_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
    validates :description, length: { maximum: 32768 }
    validates :discount_rate, numericality: true, allow_blank: true
    # discount_rate: 整数部 3 桁・小数部 2 桁
    validates :grade, inclusion: { in: %w[gold silver bronze] }, allow_blank: true
    validates :price, presence: true, numericality: true
    # price: 整数部 14 桁・小数部 2 桁
    # size: 選択値（制限なし）: S, M, L
    validates :status, presence: true, inclusion: { in: %w[draft published archived] }
    validates :stock, numericality: { only_integer: true }, allow_blank: true
    # stock: 整数部 18 桁・小数部 0 桁
    # tags: 選択値: new, sale, limited
    validates :website, format: { with: URI::DEFAULT_PARSER.make_regexp(%w[http https]) }, allow_blank: true
    validates :weight, numericality: true, allow_blank: true
    # weight: 整数部 4 桁・小数部 2 桁

    # == 入力規則 ==
    # Old_Stock_Limit: 在庫の上限（廃止）（無効な入力規則）
    #   Stock__c > 9999
    #   エラー: 在庫数は 9999 以下にしてください

    # Owner_Check: 所有者だけが編集できる（未対応の要素: $User.Id）
    #   OwnerId <> $User.Id
    #   エラー: 所有者だけが編集できます
    # TODO: 手で移植する

    # Price_Positive: 価格は 0 以上
    #   Price__c < 0
    #   ※ Salesforce の「空白を 0 として扱う」設定とは挙動が異なります
    validate :price_positive

    def price_positive
      return if price.nil?

      errors.add(:price, "価格は 0 以上で入力してください") if price < 0
    end

    # Release_Requires_Active: 発売日を入れるなら販売中にする
    #   AND(NOT(ISBLANK(Release_Date__c)), Is_Active__c = FALSE)
    validate :release_requires_active

    def release_requires_active
      errors.add(:base, "発売日を入れる場合は販売中にしてください") if !release_date.blank? && is_active == false
    end

    # == 数式項目 ==
    # Discounted_Price__c（割引後の価格）: Currency
    #   Price__c * (1 - Discount_Rate__c)
    #   ※ Salesforce の「空白を 0 として扱う」設定とは挙動が異なります
    def discounted_price
      return if price.nil? || discount_rate.nil?

      price * (1 - discount_rate)
    end

    # Owner_Name__c（所有者名）: Text（未対応の要素: Owner.Name）
    #   Owner.Name
    # TODO: 手で移植する

    # Product_Link__c（商品リンク）: Text
    #   HYPERLINK(Website__c, "商品ページを開く", "_blank")
    #   表示文字: "商品ページを開く"
    def product_link
      website
    end
  end
end
