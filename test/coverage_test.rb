# frozen_string_literal: true

require "test_helper"

# 9.4: requirements.md の受け入れ基準の番号が、どれかのテスト名に出ていること。
class CoverageTest < Minitest::Test
  REQUIREMENTS = File.join(PROJECT_ROOT, "docs/requirements.md")

  def criteria
    File.read(REQUIREMENTS).scan(/^- (R\d+\.\d+) /).flatten.uniq
  end

  def tested_ids
    Dir[File.join(PROJECT_ROOT, "test/*_test.rb")].flat_map do |path|
      File.read(path).scan(/def test_((?:R\d+_\d+_?)+)/).flatten.flat_map { |s| s.scan(/R\d+_\d+/) }
    end.map { |s| s.tr("_", ".") }.uniq
  end

  def test_criteria_are_collected
    refute_empty criteria, "受け入れ基準の番号が 1 つも集まりませんでした（正規表現を確認）"
    assert_includes criteria, "R1.1"
    assert_includes criteria, "R9.3"
  end

  def test_every_criterion_appears_in_a_test_name
    missing = criteria - tested_ids
    assert_empty missing, "テスト名に出ていない受け入れ基準: #{missing.join(', ')}"
  end
end
