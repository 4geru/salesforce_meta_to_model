# frozen_string_literal: true

require_relative "lib/salesforce_meta_to_model/version"

Gem::Specification.new do |spec|
  spec.name = "salesforce_meta_to_model"
  spec.version = SalesforceMetaToModel::VERSION
  spec.authors = ["4geru"]
  spec.summary = "Salesforce のメタデータ（SFDX の XML）を Rails の model 表現に書き出す"
  spec.description = "SFDX ソース形式の項目・入力規則・数式項目を読み、ActiveModel 形式の attribute / validates / メソッドとして .rb を生成する。"
  spec.homepage = "https://github.com/4geru/salesforce_meta_to_model"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb", "lib/**/*.yml", "exe/*", "README.md", "LICENSE.txt", "CHANGELOG.md"]
  spec.bindir = "exe"
  spec.executables = ["meta2model"]
  spec.require_paths = ["lib"]

  spec.add_dependency "i18n", ">= 1.6", "< 2"
  spec.add_dependency "rexml", "~> 3.2"
end
