# frozen_string_literal: true

require "test_helper"

class CliTest < Minitest::Test
  include TestHelpers

  def setup
    @server = start_site
    @dir = Dir.mktmpdir("wdc_cli")
  end

  def teardown
    @server.stop
    FileUtils.remove_entry(@dir)
  end

  def run_cli(*args)
    out = StringIO.new
    err = StringIO.new
    Dir.chdir(@dir) { @code = CLI.run(args, out: out, err: err) }
    [@code, out.string, err.string]
  end

  def write_config(url: @server.url("/catalogue/category/index.html"))
    cfg = config_hash(@server, @dir)
    cfg[:source][:url] = url
    cfg[:application][:log_file] = File.join(@dir, "logs", "app.log")
    cfg[:output][:directory] = File.join(@dir, "out")
    path = File.join(@dir, "settings.yml")
    File.write(path, JSON.parse(JSON.generate(cfg)).to_yaml)
    path
  end

  def test_config_run_success
    code, out, = run_cli("--config", write_config)
    assert_equal 0, code
    assert_includes out, "Стан: завершено"
    assert File.exist?(File.join(@dir, "logs", "app.log"))
    assert File.exist?(File.join(@dir, "out", "items.json"))
  end

  def test_log_file_handle_is_released_after_run
    # Windows refuses to delete a file that is still open, so no handle may leak.
    run_cli("--config", write_config)
    leaked = ObjectSpace.each_object(File).select { |f| !f.closed? && f.path.to_s.end_with?("app.log") }
    assert_empty leaked
  end

  def test_failed_run_returns_1
    code, out, err = run_cli("--config", write_config(url: @server.url("/gone")))
    assert_equal 1, code
    assert_includes out, "Стан: перервано"
    assert_includes err, "Збір перервано"
  end

  def test_missing_config_and_bad_usage
    code, _, err = run_cli("--config", "nope.yml")
    assert_equal 2, code
    assert_match(/not found/, err)
    code, _, err = run_cli("--bogus")
    assert_equal 2, code
    assert_match(/invalid option/, err)
  end

  def test_help
    code, out, = run_cli("--help")
    assert_equal 0, code
    assert_match(/--dsl/, out)
  end

  def test_dsl_run_and_invalid_dsl
    file = File.join(@dir, "p.rb")
    File.write(file, <<~RUBY)
      pipeline "CLI" do
        source "#{@server.url('/catalogue/category/index.html')}", max_pages: 1, respect_robots: false
        extract items: "article.product_pod" do
          field :name, selector: "h3 a", attr: "title"
        end
        export :json, path: "#{File.join(@dir, 'cli.json')}"
      end
    RUBY
    code, out, = run_cli("--dsl", file)
    assert_equal 0, code
    assert_includes out, "Сценарій: CLI"
    assert_equal 3, JSON.parse(File.read(File.join(@dir, "cli.json"))).size

    File.write(file, "pipeline('bad') { source 'nope' }")
    code, _, err = run_cli("--dsl", file)
    assert_equal 2, code
    assert_includes err, "Помилки в описі сценарію"
    assert_match(/no fields defined/, err)
  end
end
