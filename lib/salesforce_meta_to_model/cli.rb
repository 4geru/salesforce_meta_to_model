# frozen_string_literal: true

require "optparse"
require "fileutils"

module SalesforceMetaToModel
  # コマンドライン。Loader と Renderer をつなぐだけ。終了コードを返し、exit は呼ばない。
  class CLI
    PROGRAM = "meta2model"

    class UsageError < StandardError; end

    def self.run(argv, out: $stdout, err: $stderr)
      new(out, err).run(argv)
    end

    def initialize(out, err)
      @out = out
      @err = err
    end

    # 言語は --lang（既定 en）。処理全体をその言語で行い、終わったら元の言語に戻す。
    def run(argv)
      lang, rest = extract_lang(argv)
      SalesforceMetaToModel.with_lang(lang) { dispatch(rest) }
    rescue UsageError, Error => e # 言語の指定が誤り。既定の言語で使い方を出す
      SalesforceMetaToModel.with_lang(DEFAULT_LANG) { fail_with(e.message, usage: true) }
    end

    private

    def dispatch(argv)
      first = argv.first
      case first
      when nil, "--help", "-h" then show(SalesforceMetaToModel.t(:usage))
      when "--version", "-v" then show("#{PROGRAM} #{VERSION}\n")
      when "generate" then generate(argv.drop(1))
      else raise UsageError, SalesforceMetaToModel.t(:unknown_subcommand, name: first)
      end
    rescue UsageError, OptionParser::ParseError => e
      fail_with(e.message, usage: true)
    rescue StandardError => e # Error・SystemCallError もここに入る
      fail_with(e.message)
    end

    # --lang LANG / -l LANG / --lang=LANG を取り除き、[言語, 残りの引数] を返す。
    def extract_lang(argv)
      lang = DEFAULT_LANG
      rest = []
      args = argv.dup
      until args.empty?
        arg = args.shift
        case arg
        when "--lang", "-l"
          raise UsageError, SalesforceMetaToModel.t(:lang_missing_value, option: arg) if args.empty?

          lang = args.shift
        when /\A--lang=(.*)\z/, /\A-l(.+)\z/ then lang = Regexp.last_match(1)
        else rest << arg
        end
      end
      [lang, rest]
    end

    def show(text)
      @out.print(text)
      0
    end

    def fail_with(message, usage: false)
      @err.puts "#{PROGRAM}: #{message}"
      @err.print SalesforceMetaToModel.t(:usage) if usage
      1
    end

    def generate(args)
      opts = { namespace: "Salesforce" }
      rest = parser(opts).parse(args)
      return show(SalesforceMetaToModel.t(:usage)) if opts[:help]
      raise UsageError, SalesforceMetaToModel.t(:input_dir_required) if rest.empty?
      raise UsageError, SalesforceMetaToModel.t(:too_many_args, args: rest.drop(1).join(" ")) if rest.size > 1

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
      results.each { |_, r| r.warnings.each { |w| @err.puts SalesforceMetaToModel.t(:warning, text: w) } }
      summary(results).each { |line| @err.puts line }
      @err.puts SalesforceMetaToModel.t(:output_dir, dir: dir) if dir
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
        SalesforceMetaToModel.t(:summary_row, name: name.ljust(nw), fields: f, rules: v, formulas: m, untranslated: u)
      end
      total = results.sum { |_, r| r.stats.untranslated }
      lines << SalesforceMetaToModel.t(:summary_total, count: results.size, untranslated: total)
    end
  end
end
