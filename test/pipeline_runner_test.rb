# frozen_string_literal: true

require "test_helper"

class PipelineRunnerTest < Minitest::Test
  include TestHelpers

  def setup
    @server = start_site
    @dir = Dir.mktmpdir("wdc_runner")
  end

  def teardown
    @server.stop
    FileUtils.remove_entry(@dir)
  end

  def pipeline(url: @server.url("/catalogue/category/index.html"), &extra)
    dir = @dir
    DSL.pipeline("Books") do
      source url, max_pages: 3, next_page: "li.next a", timeout: 5, respect_robots: false
      extract items: "article.product_pod" do
        field :name, selector: "h3 a", attr: "title", required: true
        field :url, selector: "h3 a", attr: "href"
        field :price, selector: ".price_color", normalize: :price
        field :image_url, selector: ".image_container img", attr: "src"
        field :rating, selector: "p.star-rating", attr: "class", normalize: :rating
        field :category, selector: ".page-header h1", scope: :page
      end
      filter(:price) { |v| v.to_f > 0 }
      save_to :sqlite, table: "books", path: File.join(dir, "b.sqlite3")
      export :json, path: File.join(dir, "books.json")
      export :csv, path: File.join(dir, "books.csv")
      instance_eval(&extra) if extra
    end
  end

  def run_pipeline(p)
    logger, log = capture_logger
    [DSL::PipelineRunner.new(p, logger: logger).run, log]
  end

  def test_full_cycle_from_description_to_result
    summary, log = run_pipeline(pipeline)
    assert_equal :ok, summary.status
    assert_equal [5, 4, 1], [summary.fetched, summary.processed, summary.filtered_out]
    assert_equal 4, summary.inserted

    json = JSON.parse(File.read(File.join(@dir, "books.json")))
    assert_equal ["Book Five", "Book Four", "Book One", "Book Two"], json.map { |r| r["name"] }.sort
    assert_equal "Travel", json.first["category"]
    assert_equal 4, CSV.read(File.join(@dir, "books.csv"), headers: true).size

    db = DatabaseConnector.new(path: File.join(@dir, "b.sqlite3"), table: "books")
    assert_equal 4, db.count
    refute db.exists?(@server.url("/catalogue/category/free-book_3/index.html")) # filtered out
    db.close
    assert_match(/=== Books started ===/, log.string)
  end

  def test_second_run_updates_instead_of_duplicating
    run_pipeline(pipeline)
    summary, = run_pipeline(pipeline)
    assert_equal [0, 4], [summary.inserted, summary.updated]
  end

  def test_runner_uses_part_one_components
    # The injected fetcher proves the runner goes through SimpleWebsiteParser/Engine.
    calls = []
    fetcher = Object.new
    fetcher.define_singleton_method(:fetch) do |url|
      calls << url
      Page.new(url, Nokogiri::HTML("<ul><li class='b'><i>Stub</i></li></ul>"))
    end
    p = DSL.pipeline("Stub") do
      source "http://stub.test/list"
      extract(items: ".b") { field :name, selector: "i" }
    end
    summary = DSL::PipelineRunner.new(p, logger: capture_logger.first, fetcher: fetcher).run
    assert_equal ["http://stub.test/list"], calls
    assert_equal 1, summary.fetched
  end

  def test_invalid_description_fails_before_any_request
    bad = DSL.pipeline("Bad") do
      source "https://x.test"
      export :xml, path: "o"
    end
    hits_before = @server.hit_count
    err = assert_raises(DSL::InvalidPipelineError) { DSL::PipelineRunner.new(bad, logger: capture_logger.first).run }
    assert_operator err.errors.size, :>=, 2
    assert_equal hits_before, @server.hit_count
    assert_raises(DSL::InvalidPipelineError) { DSL::PipelineRunner.new(bad).validate! }
  end

  def test_stage_errors_are_handled
    # network stage
    summary, = run_pipeline(pipeline(url: @server.url("/nowhere")))
    assert_equal :failed, summary.status
    # export stage
    blocker = File.join(@dir, "blocker")
    File.write(blocker, "x")
    p = pipeline { export :yaml, path: File.join(blocker, "x", "y.yml") } # blocker is a file, not a directory
    summary, = run_pipeline(p)
    assert_equal :partial, summary.status
    assert_match(/export:/, summary.errors.join)
    assert_equal 4, summary.inserted
  end

  def test_pipeline_with_images_and_archive
    dir = @dir
    p = pipeline do
      download_images to: File.join(dir, "img"), threads: 2
      archive_to File.join(dir, "pack.zip")
    end
    summary, = run_pipeline(p)
    assert_equal 3, summary.images_downloaded # Book One, Book Two, Book Four have images
    assert File.exist?(File.join(@dir, "pack.zip"))
  end
end
