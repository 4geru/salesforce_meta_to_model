# frozen_string_literal: true

require "optparse"
require "fileutils"

module SalesforceMetaToModel
  # コマンドライン。Loader と Renderer をつなぐだけ。終了コードを返し、exit は呼ばない。
  class CLI
    PROGRAM = "meta2model"

    USAGE = <<~TEXT
      使い方:
        meta2model generate <入力ディレクトリ> [--out DIR] [--namespace NAME] [--only A,B]
        meta2model --version
        meta2model --help

      オプション:
        -o, --out DIR         DIR に オブジェクトごとのファイルを書く（無ければ作る）。省略すると標準出力
        -n, --namespace NAME  生成するモジュール名（既定: Salesforce。空文字なら名前空間なし）
        --only A,B            カンマ区切りの API 参照名だけを生成する

      例:
        meta2model generate force-app --out app/models/salesforce
    TEXT

    class UsageError < StandardError; end

    def self.run(argv, out: $stdout, err: $stderr)
      new(out, err).run(argv)
    end

    def initialize(out, err)
      @out = out
      @err = err
    end

    def run(argv)
      first = argv.first
      case first
      when nil, "--help", "-h" then show(USAGE)
      when "--version", "-v" then show("#{PROGRAM} #{VERSION}\n")
      when "generate" then generate(argv.drop(1))
      else raise UsageError, "不明なサブコマンドです: #{first}"
      end
    rescue UsageError, OptionParser::ParseError => e
      fail_with(e.message, usage: true)
    rescue StandardError => e # Error・SystemCallError もここに入る
      fail_with(e.message)
    end

    private

    def show(text)
      @out.print(text)
      0
    end

    def fail_with(message, usage: false)
      @err.puts "#{PROGRAM}: #{message}"
      @err.print USAGE if usage
      1
    end

    def generate(args)
      opts = { namespace: "Salesforce" }
      rest = parser(opts).parse(args)
      return show(USAGE) if opts[:help]
      raise UsageError, "入力ディレクトリを指定してください" if rest.empty?
      raise UsageError, "引数が多すぎます: #{rest.drop(1).join(' ')}" if rest.size > 1

      defs = Loader.load(rest.first, only: opts[:only])
      results = defs.map { |d| [d, Renderer.render(d, namespace: opts[:namespace])] }
      write(results, opts[:out])
      report(results, opts[:out])
      0
    end

    def parser(opts)
      OptionParser.new do |o|
        o.on("-o", "--out DIR") { |v| opts[:out] = v }
        o.on("-n", "--namespace NAME") { |v| opts[:namespace] = v }
        o.on("--only A,B") { |v| opts[:only] = v.split(",").map(&:strip).reject(&:empty?) }
        o.on("-h", "--help") { opts[:help] = true }
      end
    end

    def write(results, dir)
      if dir
        FileUtils.mkdir_p(dir)
        results.each { |d, r| File.write(File.join(dir, Naming.file_name(d.api_name)), r.source) }
      else
        @out.print(results.map { |_, r| r.source }.join("\n"))
      end
    end

    def report(results, dir)
      results.each { |_, r| r.warnings.each { |w| @err.puts "警告: #{w}" } }
      summary(results).each { |line| @err.puts line }
      @err.puts "出力先: #{dir}" if dir
    end

    def summary(results)
      names = results.map { |d, _| d.api_name }
      cols = %i[fields validation_rules formulas untranslated].map do |key|
        results.map { |_, r| r.stats[key].to_s }
      end
      widths = cols.map { |c| c.map(&:size).max }
      nw = names.map(&:size).max
      lines = names.each_with_index.map do |name, i|
        f, v, m, u = cols.each_with_index.map { |c, j| c[i].rjust(widths[j]) }
        "#{name.ljust(nw)}  項目 #{f}  入力規則 #{v}  数式 #{m}（未変換 #{u}）"
      end
      total = results.sum { |_, r| r.stats.untranslated }
      lines << "合計 #{results.size} オブジェクト / 未変換の数式 #{total} 件"
    end
  end
end
