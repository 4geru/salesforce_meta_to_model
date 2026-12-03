# frozen_string_literal: true

require "test_helper"
require "open3"
require "stringio"
require "tmpdir"
require "fileutils"

class CLITest < Minitest::Test
  CLI = SalesforceMetaToModel::CLI
  FILES = { "account.rb" => "Account", "order_item.rb" => "Order_Item__c", "product.rb" => "Product__c" }.freeze

  SUMMARY = <<~TEXT
    Account        項目  1  入力規則 0  数式 0（未変換 0）
    Order_Item__c  項目  3  入力規則 1  数式 0（未変換 0）
    Product__c     項目 22  入力規則 4  数式 3（未変換 2）
    合計 3 オブジェクト / 未変換の数式 2 件
  TEXT

  def run_cli(*argv)
    out = StringIO.new
    err = StringIO.new
    code = CLI.run(argv, out: out, err: err)
    [code, out.string, err.string]
  end

  # 既存のテストは日本語の出力を確かめるので、言語の指定が無ければ --lang ja を付ける
  def run_ja(*argv)
    argv = ["--lang", "ja", *argv] unless argv.any? { |a| a.match?(/\A(--lang|-l)/) }
    run_cli(*argv)
  end

  def expected(name, lang = "ja")
    File.read(File.join(PROJECT_ROOT, "test/expected", lang, name))
  end

  # --- 8.1 R1.1 ---

  def test_R1_1_generate_writes_one_file_per_object
    Dir.mktmpdir do |tmp|
      code, out, = run_ja("generate", FIXTURE_ROOT, "--out", tmp)
      assert_equal 0, code
      assert_equal "", out
      assert_equal FILES.keys.sort, Dir.children(tmp).sort
      FILES.each_key { |f| assert_equal expected(f), File.read(File.join(tmp, f)), f }
    end
  end

  def test_R1_1_creates_nested_out_directory
    Dir.mktmpdir do |tmp|
      dir = File.join(tmp, "a", "b")
      code, = run_ja("generate", FIXTURE_ROOT, "--out", dir)
      assert_equal 0, code
      assert File.exist?(File.join(dir, "account.rb"))
    end
  end

  def test_R1_1_overwrites_existing_files
    Dir.mktmpdir do |tmp|
      File.write(File.join(tmp, "account.rb"), "old")
      run_ja("generate", FIXTURE_ROOT, "--out", tmp)
      assert_equal expected("account.rb"), File.read(File.join(tmp, "account.rb"))
    end
  end

  def test_R1_1_two_runs_give_same_content
    Dir.mktmpdir do |tmp|
      run_ja("generate", FIXTURE_ROOT, "-o", tmp)
      first = FILES.keys.map { |f| File.read(File.join(tmp, f)) }
      run_ja("generate", FIXTURE_ROOT, "-o", tmp)
      assert_equal first, FILES.keys.map { |f| File.read(File.join(tmp, f)) }
    end
  end

  def test_R1_1_options_may_come_before_input_dir
    Dir.mktmpdir do |tmp|
      code, = run_ja("generate", "--out", tmp, FIXTURE_ROOT)
      assert_equal 0, code
      assert_equal 3, Dir.children(tmp).size
    end
  end

  # --- 8.2 R1.2 R1.3 R1.4 ---

  def test_R1_2_without_out_prints_all_code_separated_by_blank_line
    code, out, = run_ja("generate", FIXTURE_ROOT)
    assert_equal 0, code
    assert_equal [expected("account.rb"), expected("order_item.rb"), expected("product.rb")].join("\n"), out
  end

  def test_R1_2_single_object_has_no_extra_blank_line
    _, out, = run_ja("generate", FIXTURE_ROOT, "--only", "Account")
    assert_equal expected("account.rb"), out
  end

  def test_R1_3_namespace_option
    _, out, = run_ja("generate", FIXTURE_ROOT, "--namespace", "Crm", "--only", "Account")
    assert_includes out, "module Crm\n"
    refute_includes out, "module Salesforce"
  end

  def test_R1_3_short_namespace_option
    _, out, = run_ja("generate", FIXTURE_ROOT, "-n", "Crm", "--only", "Account")
    assert_includes out, "module Crm\n"
  end

  def test_R1_3_empty_namespace_means_no_module
    code, out, = run_ja("generate", FIXTURE_ROOT, "--namespace", "", "--only", "Account")
    assert_equal 0, code
    refute_includes out, "module "
    assert_includes out, "class Account"
  end

  def test_R1_4_only_one_object
    code, out, = run_ja("generate", FIXTURE_ROOT, "--only", "Product__c")
    assert_equal 0, code
    assert_includes out, "class Product"
    refute_includes out, "class Account"
  end

  def test_R1_4_only_two_objects
    _, out, = run_ja("generate", FIXTURE_ROOT, "--only", "Product__c,Account")
    assert_includes out, "class Product"
    assert_includes out, "class Account"
    refute_includes out, "class OrderItem"
  end

  def test_R1_4_only_tolerates_spaces
    _, out, = run_ja("generate", FIXTURE_ROOT, "--only", " Product__c , Account ")
    assert_includes out, "class Product"
    assert_includes out, "class Account"
  end

  def test_R1_4_only_unknown_object_returns_1
    code, out, err = run_ja("generate", FIXTURE_ROOT, "--only", "Nope__c")
    assert_equal 1, code
    assert_equal "", out
    assert_match(/\Ameta2model: /, err)
  end

  def test_R1_4_only_with_out_writes_only_that_file
    Dir.mktmpdir do |tmp|
      run_ja("generate", FIXTURE_ROOT, "--only", "Product__c", "--out", tmp)
      assert_equal ["product.rb"], Dir.children(tmp)
    end
  end

  # --- 8.3 R1.6 ---

  def test_R1_6_summary_goes_to_err
    code, out, err = run_ja("generate", FIXTURE_ROOT)
    assert_equal 0, code
    assert_equal SUMMARY, err
    refute_includes out, "合計"
    refute_includes out, "入力規則 4"
  end

  def test_R1_6_summary_with_out_adds_destination_line
    Dir.mktmpdir do |tmp|
      code, out, err = run_ja("generate", FIXTURE_ROOT, "--out", tmp)
      assert_equal 0, code
      assert_equal "", out
      assert_equal "#{SUMMARY}出力先: #{tmp}\n", err
    end
  end

  def test_R1_6_warnings_come_before_summary
    warning = "Account: テスト用の警告"
    original = SalesforceMetaToModel::Renderer.method(:render)
    SalesforceMetaToModel::Renderer.define_singleton_method(:render) do |*args, **kw|
      r = original.call(*args, **kw)
      r.warnings << warning
      r
    end
    begin
      _, _, err = run_ja("generate", FIXTURE_ROOT, "--only", "Account")
    ensure
      SalesforceMetaToModel::Renderer.define_singleton_method(:render, original)
    end
    assert err.start_with?("警告: #{warning}\n"), err
    assert_includes err, "合計 1 オブジェクト"
  end

  # --- 8.4 R1.5 と終了コード ---

  def test_R1_5_untranslatable_formula_still_exits_0
    code, _, err = run_ja("generate", FIXTURE_ROOT)
    assert_equal 0, code
    assert_includes err, "未変換の数式 2 件"
  end

  def test_R1_5_missing_input_dir_returns_1_with_reason
    code, out, err = run_ja("generate", File.join(FIXTURE_ROOT, "nothing-here"))
    assert_equal 1, code
    assert_equal "", out
    assert_match(/\Ameta2model: .*見つかりません/, err)
    refute_includes err, "Usage"
  end

  def test_R1_5_empty_dir_returns_1
    Dir.mktmpdir do |tmp|
      code, _, err = run_ja("generate", tmp)
      assert_equal 1, code
      assert_match(/\Ameta2model: /, err)
    end
  end

  def test_R1_5_no_input_dir_returns_1_with_usage
    code, out, err = run_ja("generate")
    assert_equal 1, code
    assert_equal "", out
    assert_match(/^meta2model: /, err)
    assert_includes err, "meta2model generate <入力ディレクトリ>"
  end

  def test_R1_5_unknown_subcommand_returns_1_with_usage
    code, _, err = run_ja("build", FIXTURE_ROOT)
    assert_equal 1, code
    assert_includes err, "build"
    assert_includes err, "meta2model generate <入力ディレクトリ>"
  end

  def test_R1_5_unknown_option_returns_1_with_usage
    code, out, err = run_ja("generate", FIXTURE_ROOT, "--bogus")
    assert_equal 1, code
    assert_equal "", out
    assert_includes err, "--bogus"
    assert_includes err, "meta2model generate <入力ディレクトリ>"
  end

  def test_R1_5_option_missing_argument_returns_1
    code, _, err = run_ja("generate", FIXTURE_ROOT, "--out")
    assert_equal 1, code
    assert_match(/^meta2model: /, err)
  end

  def test_R1_5_extra_argument_returns_1_with_usage
    code, out, err = run_ja("generate", FIXTURE_ROOT, "extra")
    assert_equal 1, code
    assert_equal "", out
    assert_includes err, "extra"
    assert_includes err, "meta2model generate <入力ディレクトリ>"
  end

  def test_R1_5_unwritable_out_returns_1
    Dir.mktmpdir do |tmp|
      blocker = File.join(tmp, "file")
      File.write(blocker, "x")
      code, _, err = run_ja("generate", FIXTURE_ROOT, "--out", File.join(blocker, "sub"))
      assert_equal 1, code
      assert_match(/\Ameta2model: /, err)
    end
  end

  def test_R1_5_unexpected_standard_error_becomes_message
    original = SalesforceMetaToModel::Loader.method(:load)
    SalesforceMetaToModel::Loader.define_singleton_method(:load) { |*_a, **_k| raise "boom" }
    begin
      code, _, err = run_ja("generate", FIXTURE_ROOT)
      assert_equal 1, code
      assert_equal "meta2model: boom\n", err
    ensure
      SalesforceMetaToModel::Loader.define_singleton_method(:load, original)
    end
  end

  def test_R1_5_help_variants_exit_0
    [["--help"], ["-h"], []].each do |argv|
      code, out, err = run_ja(*argv)
      assert_equal 0, code, argv.inspect
      assert_equal "", err
      assert_includes out, "meta2model generate <入力ディレクトリ>"
      assert_includes out, "--out"
      assert_includes out, "--namespace"
      assert_includes out, "--only"
      assert_includes out, "meta2model generate force-app --out app/models/salesforce"
    end
  end

  def test_R1_5_version_variants
    ["--version", "-v"].each do |flag|
      code, out, err = run_ja(flag)
      assert_equal 0, code
      assert_equal "meta2model #{SalesforceMetaToModel::VERSION}\n", out
      assert_equal "", err
    end
  end

  # --- 実行ファイル ---

  def exe(*args)
    Open3.capture3("ruby", File.join(PROJECT_ROOT, "exe/meta2model"), *args)
  end

  def test_R1_1_exe_generate_succeeds
    Dir.mktmpdir do |tmp|
      _, _, status = exe("--lang", "ja", "generate", FIXTURE_ROOT, "--out", tmp)
      assert_equal 0, status.exitstatus
      assert_equal expected("product.rb"), File.read(File.join(tmp, "product.rb"))
    end
  end

  def test_R1_5_exe_missing_input_dir_exits_1
    _, err, status = exe("--lang", "ja", "generate", File.join(FIXTURE_ROOT, "nothing-here"))
    assert_equal 1, status.exitstatus
    assert_match(/meta2model: .*見つかりません/, err)
  end
end
