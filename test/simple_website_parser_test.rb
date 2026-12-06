# frozen_string_literal: true

require "test_helper"

class SimpleWebsiteParserTest < Minitest::Test
  include TestHelpers

  def setup
    @server = start_site
  end

  def teardown = @server.stop

  def test_parses_all_pages_and_skips_broken_records
    logger, log = capture_logger
    items = parser_for(@server, logger: logger).parse
    assert_equal 5, items.size
    assert_equal ["Book One", "Book Two", "Free Book", "Book Four", "Book Five"], items.map(&:name)
    assert_match(/missing|name must not be empty|skipped/i, log.string) # the broken record was reported
  end

  def test_field_values_normalization_and_page_scope
    one = parser_for(@server).parse.find_by(name: "Book One")
    assert_in_delta 51.77, one.price
    assert_equal "Travel", one.category
    assert_equal 3, one[:rating]
    assert_equal "In stock", one[:availability]
  end

  def test_relative_urls_become_absolute
    one = parser_for(@server).parse.find_by(name: "Book One")
    assert_equal @server.url("/catalogue/category/book-one_1/index.html"), one.url
    assert_equal @server.url("/media/cache/one.png"), one.image_url
  end

  def test_thousands_separator_price
    assert_in_delta 1045.0, parser_for(@server).parse.find_by(name: "Book Five").price
  end

  def test_max_pages_limits_pagination
    items = parser_for(@server, max_pages: 1).parse
    assert_equal 3, items.size
    assert_equal 0, @server.hits["/catalogue/category/page-2.html"]
  end

  def test_no_pagination_without_next_selector
    assert_equal 3, parser_for(@server, next_page_selector: nil).parse.size
  end

  def test_pagination_loop_is_detected
    @server.route("/loop.html", body: '<article class="product_pod"><h3><a title="L" href="l">L</a></h3></article><li class="next"><a href="loop.html">n</a></li>')
    items = parser_for(@server, url: @server.url("/loop.html"), max_pages: 10).parse
    assert_equal 1, items.size
    assert_equal 1, @server.hits["/loop.html"]
  end

  def test_missing_elements_give_warning_and_empty_result
    @server.route("/empty.html", body: fixture("empty_page.html"))
    logger, log = capture_logger
    items = parser_for(@server, url: @server.url("/empty.html"), logger: logger).parse
    assert_empty items
    assert_match(/No elements match item_selector/, log.string)
  end

  def test_malformed_html_is_still_parsed
    @server.route("/broken.html", body: fixture("broken_page.html"))
    items = parser_for(@server, url: @server.url("/broken.html")).parse
    assert_equal "Broken But Parsable", items.first.name
    assert_in_delta 5.5, items.first.price
  end

  def test_http_error_on_first_page_raises_network_error
    err = assert_raises(NetworkError) { parser_for(@server, url: @server.url("/missing")).parse }
    assert_match(/404/, err.message)
  end

  def test_connection_refused_raises_network_error
    socket = TCPServer.new("127.0.0.1", 0) # grab a free port ...
    dead_url = "http://127.0.0.1:#{socket.addr[1]}/x"
    socket.close                            # ... and release it: nobody listens there now
    assert_raises(NetworkError) { parser_for(@server, url: dead_url).parse }
  end

  def test_timeout_raises_network_error
    @server.route("/slow.html", body: "<html></html>", delay: 2)
    assert_raises(NetworkError) { parser_for(@server, url: @server.url("/slow.html"), timeout: 1).parse }
  end

  def test_non_html_response_raises_parsing_error
    @server.route("/data.png", body: PNG_BYTES, type: "image/png")
    assert_raises(ParsingError) { parser_for(@server, url: @server.url("/data.png")).parse }
  end

  def test_failure_on_later_page_returns_partial_result
    @server.route("/catalogue/category/page-2.html", body: "x", status: 500)
    parser = parser_for(@server)
    items = parser.parse
    assert_equal 3, items.size
    assert_equal 1, parser.errors.size
    assert_match(/500/, parser.errors.first)
  end

  def test_column_mode_without_item_selector
    @server.route("/columns.html", body: fixture("column_page.html"))
    fields = { name: { selector: ".product-title" }, price: { selector: ".product-price", normalize: "price" } }
    items = parser_for(@server, url: @server.url("/columns.html"), fields: fields, item_selector: nil,
                                next_page_selector: nil).parse
    assert_equal %w[Alpha Beta Gamma], items.map(&:name)
    assert_equal [10.5, 0.0, 1234.5], items.map(&:price)
    assert items.all? { |i| i.url.include?("#item-") } # generated unique key
    assert_equal 3, items.map(&:url).uniq.size
  end

  def test_default_category
    @server.route("/columns.html", body: fixture("column_page.html"))
    items = parser_for(@server, url: @server.url("/columns.html"), fields: { name: ".product-title" },
                                item_selector: nil, next_page_selector: nil, default_category: "Misc").parse
    assert_equal ["Misc"], items.map(&:category).uniq
  end

  def test_items_is_lazy_and_makes_no_requests_until_consumed
    stream = parser_for(@server).items
    assert_kind_of Enumerator::Lazy, stream
    assert_equal 0, @server.hit_count
    stream.first(1)
    assert_equal 1, @server.hits["/catalogue/category/index.html"]
  end

  def test_later_pages_are_only_fetched_when_needed
    parser = parser_for(@server)
    assert_equal 3, parser.items.first(3).size            # page 1 has exactly 3 records
    assert_equal 0, @server.hits["/catalogue/category/page-2.html"]
    assert_equal 4, parser.items.first(4).size            # the 4th record needs page 2
    assert_equal 1, @server.hits["/catalogue/category/page-2.html"]
  end

  def test_lazy_chain_with_early_stop
    names = parser_for(@server).items.select { |i| i.price.to_f > 20 }.map(&:name).first(1)
    assert_equal ["Book One"], names
    assert_equal 0, @server.hits["/catalogue/category/page-2.html"]
  end

  def test_parse_equals_full_consumption_of_items
    parser = parser_for(@server)
    assert_equal parser.items.to_a, parser.parse.to_a
  end

  def test_setup_validation
    assert_raises(ConfigError) { parser_for(@server, url: "") }
    assert_raises(ConfigError) { parser_for(@server, fields: {}) }
    assert_raises(ConfigError) { parser_for(@server, max_pages: 0) }
    err = assert_raises(ConfigError) { parser_for(@server, fields: { name: { selector: "div[[" } }) }
    assert_match(/not valid CSS/, err.message)
    assert_raises(ConfigError) { parser_for(@server, item_selector: "###") }
    assert_raises(ConfigError) { parser_for(@server, fields: { name: { selector: "h3", normalize: "bogus" } }) }
  end

  def test_injected_fetcher_is_used
    fetcher = Object.new
    def fetcher.fetch(url)
      Page.new(url, Nokogiri::HTML('<div class="r"><b>Z</b></div>'))
    end
    items = SimpleWebsiteParser.new(url: "http://stub.test/", fields: { name: "b" }, item_selector: ".r",
                                    fetcher: fetcher).parse
    assert_equal ["Z"], items.map(&:name)
  end
end
