# frozen_string_literal: true

require "test_helper"
require "active_model"
require "active_support/core_ext"
require "uri"
require "tmpdir"
require "open3"
require "stringio"
require "rubygems/package"

# 部品をつないだ全体の動き（fixture と実データ）と、gem としての体裁を確かめる。
class IntegrationTest < Minitest::Test
  SMR = SalesforceMetaToModel
  REAL_SRC = ENV.fetch("META2MODEL_REAL_SRC", "")
  @@ns_counter = 0

  def self.next_namespace(prefix)
    @@ns_counter += 1
    "#{prefix}#{@@ns_counter}"
  end

  def render_fixture(namespace: "Salesforce")
    SMR::Loader.load(FIXTURE_ROOT).map { |d| [d, SMR::Renderer.render(d, namespace: namespace)] }
  end

  # 生成した source を一時ファイルに書いて load する（定数の衝突は名前空間で避ける）。
  def load_all(pairs)
    Dir.mktmpdir do |dir|
      pairs.each_with_index do |(_d, r), i|
        path = File.join(dir, "gen#{i}.rb")
        File.write(path, r.source)
        load path
      end
    end
  end
  def setup_fixture_models
    ns = self.class.next_namespace("IntegrationFixture")
    load_all(render_fixture(namespace: ns))
    Object.const_get(ns)
  end

  def errors_of(obj, attr = nil)
    obj.valid?
    attr ? obj.errors[attr] : obj.errors
  end

  def product(ns, **attrs)
    ns::Product.new(**attrs)
  end

  def valid_product(ns, **attrs)
    product(ns, code: "A1", price: 100, status: "draft", **attrs)
  end

  # ---- 9.1 ----

  def test_R8_1_generated_fixture_files_have_no_syntax_errors
    results = render_fixture
    assert_equal 3, results.size
    results.each do |d, r|
      iseq = RubyVM::InstructionSequence.compile(r.source, d.api_name)
      refute_nil iseq
    end
  end

  # ---- 9.2 ----

  def test_R8_3_generated_models_load_and_validate
    ns = setup_fixture_models
    %i[Product OrderItem Account].each do |k|
      klass = ns.const_get(k)
      klass.new.valid? # 例外が出ないこと
    end
  end

  def test_R8_3_product_required_fields_are_reported
    ns = setup_fixture_models
    errs = product(ns, status: nil).tap(&:valid?).errors
    %i[code price status].each { |a| assert errs.key?(a), "#{a} が必須として報告されない" }
    assert valid_product(ns).valid?
  end

  def test_R8_3_product_negative_price_rule
    ns = setup_fixture_models
    assert_includes errors_of(valid_product(ns, price: -1), :price), "価格は 0 以上で入力してください"
    assert_empty errors_of(valid_product(ns, price: 0), :price)
  end

  def test_R8_3_product_release_requires_active_rule
    ns = setup_fixture_models
    bad = valid_product(ns, release_date: Date.new(2026, 1, 1), is_active: false)
    refute bad.valid?
    refute_empty bad.errors[:base]
    ok = valid_product(ns, release_date: Date.new(2026, 1, 1), is_active: true)
    assert_empty errors_of(ok, :base)
  end

  def test_R8_3_product_status_inclusion
    ns = setup_fixture_models
    refute_empty errors_of(valid_product(ns, status: "unknown"), :status)
    assert_empty errors_of(valid_product(ns, status: "published"), :status)
  end

  def test_R8_3_product_code_length
    ns = setup_fixture_models
    refute_empty errors_of(valid_product(ns, code: "a" * 81), :code)
    assert_empty errors_of(valid_product(ns, code: "a" * 80), :code)
  end

  def test_R8_3_product_email_format
    ns = setup_fixture_models
    refute_empty errors_of(valid_product(ns, contact_email: "x"), :contact_email)
    assert_empty errors_of(valid_product(ns, contact_email: "a@example.com"), :contact_email)
    assert_empty errors_of(valid_product(ns, contact_email: ""), :contact_email)
  end

  def test_R8_3_product_website_format
    ns = setup_fixture_models
    refute_empty errors_of(valid_product(ns, website: "ftp://x"), :website)
    assert_empty errors_of(valid_product(ns, website: "https://example.com"), :website)
  end

  # attribute :integer は代入時に 1.5 を 1 に変換する（ActiveModel の仕様）。
  # そのため検証の時点では整数になっており、小数を代入してもエラーにはならない。
  def test_R8_3_product_stock_is_cast_to_integer
    ns = setup_fixture_models
    product = valid_product(ns, stock: 1.5)
    assert_equal 1, product.stock
    assert_empty errors_of(product, :stock)
    assert_empty errors_of(valid_product(ns, stock: 3), :stock)
  end

  def test_R8_3_product_defaults
    ns = setup_fixture_models
    a = ns::Product.new
    b = ns::Product.new
    assert_equal true, a.is_active
    assert_equal "draft", a.status
    assert_equal 0, a.stock
    assert_equal [], a.tags
    a.tags << "new"
    assert_equal [], b.tags
  end

  def test_R8_3_product_formula_methods
    ns = setup_fixture_models
    assert_equal 90, valid_product(ns, price: 100, discount_rate: 0.1).discounted_price
    assert_nil valid_product(ns, price: nil, discount_rate: 0.1).discounted_price
    assert_nil valid_product(ns, price: 100, discount_rate: nil).discounted_price
    assert_equal "https://example.com", valid_product(ns, website: "https://example.com").product_link
  end

  def test_R8_3_untranslated_items_define_nothing
    ns = setup_fixture_models
    refute_respond_to ns::Product.new, :owner_name
    refute ns::Product.new.respond_to?(:owner_check)
    refute ns::Product.private_method_defined?(:owner_check)
    refute ns::Product.method_defined?(:owner_name)
    # 無効な Old_Stock_Limit は効かない
    errs = valid_product(ns, stock: 99_999).tap(&:valid?).errors.full_messages.join
    refute_includes errs, "在庫数は 9999 以下にしてください"
  end

  def test_R8_3_order_item_rules
    ns = setup_fixture_models
    errs = ns::OrderItem.new(product_id: "a", quantity: 0).tap(&:valid?).errors
    assert_includes errs[:quantity], "数量は 1 以上で入力してください"
    assert_empty ns::OrderItem.new(product_id: "a", quantity: 1).tap(&:valid?).errors[:quantity]
    refute_empty ns::OrderItem.new(quantity: 1).tap(&:valid?).errors[:product_id]
  end

  def test_R8_3_account_rank_inclusion
    ns = setup_fixture_models
    refute_empty errors_of(ns::Account.new(rank: "Z"), :rank)
    assert_empty errors_of(ns::Account.new(rank: "A"), :rank)
    assert_empty errors_of(ns::Account.new, :rank)
  end

  # ---- 9.3 ----

  def real_src_or_skip
    skip "実データ #{REAL_SRC} が無い環境" unless Dir.exist?(REAL_SRC)
    REAL_SRC
  end

  def real_results(namespace: "Salesforce")
    SMR::Loader.load(real_src_or_skip).map { |d| [d, SMR::Renderer.render(d, namespace: namespace)] }
  end

  def test_R9_3_real_metadata_generates_all_objects
    results = real_results
    assert_equal 15, results.size
    results.each do |d, r|
      refute_nil RubyVM::InstructionSequence.compile(r.source, d.api_name)
    end
    stats = results.map { |_d, r| r.stats }
    assert_equal 41, stats.sum(&:fields)
    assert_equal 2, stats.sum(&:formulas)
    assert_equal 0, stats.sum(&:untranslated)
  end

  def test_R9_3_real_metadata_cli_writes_all_files
    src = real_src_or_skip
    Dir.mktmpdir do |dir|
      out = StringIO.new
      err = StringIO.new
      code = SMR::CLI.run(["generate", src, "--out", dir], out: out, err: err)
      assert_equal 0, code, err.string
      assert_equal 15, Dir[File.join(dir, "*.rb")].size
    end
  end

  def test_R9_3_real_models_load_and_validate
    ns = self.class.next_namespace("IntegrationReal")
    results = real_results(namespace: ns)
    load_all(results)
    mod = Object.const_get(ns)
    classes = results.map { |_d, r| r.source[/^\s*class (\w+)/, 1] }
    assert_equal 15, classes.compact.size
    classes.each { |c| mod.const_get(c).new.valid? }
  end

  def test_R9_3_real_formula_methods_work
    ns = self.class.next_namespace("IntegrationRealFormula")
    load_all(real_results(namespace: ns))
    mod = Object.const_get(ns)
    assert_equal "https://example.com/a", mod::Article.new(url: "https://example.com/a").article_link
    assert_equal "https://zenn.dev/abc", mod::Author.new(platform: "zenn", platform_username: "abc").author_link
    assert_equal "", mod::Author.new(platform: "unknown", platform_username: "abc").author_link
  end

  # ---- 9.5 ----

  def build_gem
    Dir.mktmpdir do |tmp|
      path = File.join(tmp, "x.gem")
      _out, err, status = Open3.capture3("gem", "build", "salesforce_meta_to_model.gemspec", "--output", path,
                                         chdir: PROJECT_ROOT)
      yield path, err, status
    end
  end

  def test_R9_1_gem_builds_without_warnings
    build_gem do |path, err, status|
      assert status.success?, err
      refute_match(/WARNING/, err)
      files = Gem::Package.new(path).spec.files
      assert_includes files, "exe/meta2model"
      assert_includes files, "lib/salesforce_meta_to_model.rb"
    end
  end

  def test_R9_2_runtime_dependencies_are_only_rexml_and_i18n
    spec = Gem::Specification.load(File.join(PROJECT_ROOT, "salesforce_meta_to_model.gemspec"))
    assert_equal %w[i18n rexml], spec.runtime_dependencies.map(&:name).sort
  end
end
