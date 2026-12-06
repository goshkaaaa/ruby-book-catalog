# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "stringio"
require "webrick"
require_relative "../lib/web_data_collector"

include WebDataCollector # rubocop:disable Style/MixinUsage - convenience in tests only

# 1x1 PNG
PNG_BYTES = [
  "89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4" \
  "890000000d49444154789c6360000002000001e221bc330000000049454e44ae426082"
].pack("H*").freeze

module TestHelpers
  FIXTURES = File.expand_path("fixtures", __dir__)

  def fixture(name) = File.read(File.join(FIXTURES, name))

  # Logger writing into a StringIO so tests can assert on log messages.
  def capture_logger(level: "debug")
    io = StringIO.new
    [AppLogger.build(io: io, level: level), io]
  end

  def with_tmpdir(&block) = Dir.mktmpdir("wdc_test", &block)

  # Starts a local server serving the category fixtures + images.
  def start_site
    server = TestServer.new
    server.route("/catalogue/category/index.html", body: fixture("category_page1.html"))
    server.route("/catalogue/category/page-2.html", body: fixture("category_page2.html"))
    %w[one two free four].each { |n| server.route("/media/cache/#{n}.png", body: PNG_BYTES, type: "image/png") }
    server
  end

  def book_fields
    {
      name: { selector: "h3 a", attr: "title", required: true },
      url: { selector: "h3 a", attr: "href" },
      price: { selector: ".price_color", normalize: "price" },
      rating: { selector: "p.star-rating", attr: "class", normalize: "rating" },
      availability: { selector: ".availability", normalize: "strip" },
      image_url: { selector: ".image_container img", attr: "src" },
      category: { selector: ".page-header h1", scope: "page" }
    }
  end

  def parser_for(server, logger: nil, **overrides)
    SimpleWebsiteParser.new(**{ url: server.url("/catalogue/category/index.html"), fields: book_fields,
                                item_selector: "article.product_pod", next_page_selector: "li.next a",
                                max_pages: 3, respect_robots: false, timeout: 5, logger: logger }.merge(overrides))
  end

  # Hash for Configurator.from_hash pointing at the local server and tmp dir.
  def config_hash(server, dir, **sections)
    {
      application: { name: "test", log_level: "debug" },
      source: { url: server.url("/catalogue/category/index.html"), item_selector: "article.product_pod",
                next_page_selector: "li.next a", max_pages: 3, respect_robots: false, timeout: 5,
                fields: book_fields },
      database: { path: File.join(dir, "test.sqlite3"), table: "items" },
      output: { directory: File.join(dir, "out"), format: "json", filename: "items" }
    }.merge(sections)
  end
end

# Minimal programmable HTTP server (WEBrick) for network tests.
class TestServer
  attr_reader :hits

  def initialize
    @routes = {}
    @hits = Hash.new(0)
    @lock = Mutex.new
    @server = WEBrick::HTTPServer.new(Port: 0, BindAddress: "127.0.0.1",
                                      Logger: WEBrick::Log.new(File::NULL), AccessLog: [])
    @server.mount_proc("/") { |req, res| handle(req, res) }
    @thread = Thread.new { @server.start }
  end

  def port = (@port ||= @server.listeners.first.addr[1])

  def url(path) = "http://127.0.0.1:#{port}#{path}"

  def route(path, body: "", status: 200, type: "text/html; charset=utf-8", delay: 0)
    @routes[path] = { body: body, status: status, type: type, delay: delay }
  end

  def hit_count = @lock.synchronize { @hits.values.sum }

  def stop
    @server.shutdown
    @thread.join(2)
  end

  private

  def handle(req, res)
    @lock.synchronize { @hits[req.path] += 1 } unless req.path == "/robots.txt"
    route = @routes[req.path]
    if route.nil?
      res.status = 404
      res.body = "not found"
      return
    end
    sleep(route[:delay]) if route[:delay].positive?
    res.status = route[:status]
    res["Content-Type"] = route[:type]
    res.body = route[:body]
  end
end
