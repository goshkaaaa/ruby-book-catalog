# frozen_string_literal: true

require "test_helper"

class EngineTest < Minitest::Test
  include TestHelpers

  def setup
    @server = start_site
    @dir = Dir.mktmpdir("wdc_engine")
  end

  def teardown
    @server.stop
    FileUtils.remove_entry(@dir)
  end

  def engine(overrides = {}, filters: [])
    config = Configurator.from_hash(config_hash(@server, @dir, **overrides))
    @logger, @log = capture_logger
    Engine.new(config, filters: filters, logger: @logger)
  end

  def db_count
    db = DatabaseConnector.new(path: File.join(@dir, "test.sqlite3"), table: "items")
    db.count.tap { db.close }
  end

  def test_full_cycle
    summary = engine.run
    assert_equal :ok, summary.status
    assert summary.success?
    assert_equal [5, 5, 5, 0], [summary.fetched, summary.processed, summary.inserted, summary.updated]
    assert_equal 5, db_count
    data = JSON.parse(File.read(File.join(@dir, "out", "items.json")))
    assert_equal 5, data.size
    assert_equal [File.join(@dir, "out", "items.json")], summary.exported
    assert_match(/started/, @log.string)
    assert_includes @log.string, @server.url("/catalogue/category/index.html")
    assert_match(/Fetched 5 record/, @log.string)
    assert_match(/inserted/, @log.string)
    assert_includes summary.to_s, "Нових записів у БД: 5, оновлено: 0"
  end

  def test_rerun_does_not_create_duplicates
    engine.run
    summary = engine.run
    assert_equal [0, 5], [summary.inserted, summary.updated]
    assert_equal 5, db_count
  end

  def test_filters_limit_what_is_saved_and_exported
    filters = [ItemFilter.new(:price) { |v| v.to_f > 0 }, ItemFilter.new(:rating) { |v| v.to_i >= 2 }]
    summary = engine({}, filters: filters).run
    assert_equal [5, 3, 2], [summary.fetched, summary.processed, summary.filtered_out]
    assert_equal %w[Book\ One Book\ Four Book\ Five].sort, JSON.parse(File.read(summary.exported.first)).map { |r| r["name"] }.sort
    assert_equal 3, db_count
  end

  def test_whole_item_filter_and_raising_filter
    summary = engine({}, filters: [ItemFilter.new { |i| i.name.end_with?("One") }]).run
    assert_equal 1, summary.processed
    summary = engine({}, filters: [ItemFilter.new(:price) { |_| raise "boom" }]).run
    assert_equal 0, summary.processed
    assert_match(/raised RuntimeError/, @log.string)
    assert_equal :ok, summary.status
  end

  def test_network_failure_gives_failed_summary_without_raising
    config = config_hash(@server, @dir)
    config[:source][:url] = @server.url("/does-not-exist")
    @logger, @log = capture_logger
    summary = Engine.new(Configurator.from_hash(config), logger: @logger).run
    assert_equal :failed, summary.status
    refute summary.success?
    assert_match(/404/, summary.errors.first)
    assert_match(/Critical error \(WebDataCollector::NetworkError\)/, @log.string)
    assert_equal 0, summary.inserted
  end

  def test_changed_page_structure_is_reported
    @server.route("/catalogue/category/index.html", body: fixture("empty_page.html"))
    summary = engine.run
    assert_equal :partial, summary.status
    assert_match(/No records were extracted/, summary.errors.first)
    refute File.exist?(File.join(@dir, "out", "items.json"))
  end

  def test_later_page_failure_is_partial
    @server.route("/catalogue/category/page-2.html", status: 503, body: "down")
    summary = engine.run
    assert_equal :partial, summary.status
    assert_equal 3, summary.inserted
    assert_match(/503/, summary.errors.join)
  end

  def test_database_error_is_critical
    bad = config_hash(@server, @dir, database: { path: @dir, table: "items" }) # a directory, not a file
    summary = Engine.new(Configurator.from_hash(bad), logger: capture_logger.first).run
    assert_equal :failed, summary.status
    assert_match(/Cannot open database/, summary.errors.first)
  end

  def test_export_failure_is_partial_but_data_is_saved
    blocker = File.join(@dir, "blocker")
    File.write(blocker, "x")
    summary = engine({ output: { format: "json", path: File.join(blocker, "sub", "x.json") } }).run
    assert_equal :partial, summary.status
    assert_match(/export:/, summary.errors.first)
    assert_equal 5, db_count
  end

  def test_images_csv_and_zip_extensions
    cfg = { output: [{ format: "json", path: File.join(@dir, "out", "i.json") },
                     { format: "csv", path: File.join(@dir, "out", "i.csv") }],
            images: { enabled: true, directory: File.join(@dir, "out", "images"), threads: 3 },
            archive: { enabled: true, path: File.join(@dir, "out", "all.zip") } }
    summary = engine(cfg).run
    assert_equal :ok, summary.status # "Book Five" simply has no image URL: nothing to fail
    assert_equal 4, summary.images_downloaded
    names = Zip::File.open(summary.archive_path) { |z| z.map(&:name) }
    assert_includes names, "i.json"
    assert_includes names, "i.csv"
    assert_equal 4, names.count { |n| n.start_with?("images/") }
    assert_equal 4, CSV.read(File.join(@dir, "out", "i.csv"), headers: true).count { |r| r["image_path"] }
  end

  def test_database_can_be_disabled
    summary = engine({ database: { enabled: false } }).run
    assert_equal 0, summary.inserted
    refute File.exist?(File.join(@dir, "test.sqlite3"))
    assert File.exist?(summary.exported.first)
  end

  def test_unexpected_error_does_not_escape
    fetcher = Object.new
    def fetcher.fetch(_url) = raise(NoMethodError, "bug")
    config = Configurator.from_hash(config_hash(@server, @dir))
    summary = Engine.new(config, logger: capture_logger.first, fetcher: fetcher).run
    assert_equal :failed, summary.status
    assert_match(/Unexpected error/, summary.errors.first)
  end
end
