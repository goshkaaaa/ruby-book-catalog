# frozen_string_literal: true

require "digest"
require "logger"
require "uri"

module WebDataCollector
  class SimpleWebsiteParser
    attr_reader :errors

    def self.from_config(source, logger: nil, fetcher: nil)
      new(url: source[:url], fields: source[:fields], item_selector: source[:item_selector],
          next_page_selector: source[:next_page_selector], max_pages: source[:max_pages],
          delay: source[:delay], timeout: source[:timeout], user_agent: source[:user_agent],
          respect_robots: source[:respect_robots], default_category: source[:default_category],
          logger: logger, fetcher: fetcher)
    end

    def initialize(url:, fields:, item_selector: nil, next_page_selector: nil, max_pages: 1, delay: 0,
                   timeout: 15, user_agent: MechanizeFetcher::DEFAULT_USER_AGENT, respect_robots: true,
                   default_category: nil, logger: nil, fetcher: nil)
      @url = url
      @rules = build_rules(fields)
      @item_selector = item_selector
      @next_page_selector = next_page_selector
      @max_pages = Integer(max_pages || 1)
      @delay = delay.to_f
      @default_category = default_category
      @logger = logger || Logger.new(File::NULL)
      @fetcher = fetcher || MechanizeFetcher.new(timeout: timeout || 15,
                                                 user_agent: user_agent || MechanizeFetcher::DEFAULT_USER_AGENT,
                                                 respect_robots: respect_robots)
      @errors = []
      validate_setup!
    end

    def items
      pages.with_index(1).flat_map do |page, number|
        found = extract_items(page)
        @logger.info("Page #{number}: #{page.url} -> #{found.size} item(s)")
        found
      end
    end

    def parse
      ItemCollection.new(items)
    end

    def pages
      Enumerator.new do |yielder|
        @errors = []
        visited = []
        url = @url
        while url && visited.size < @max_pages && !visited.include?(url)
          sleep(@delay) if @delay.positive? && !visited.empty?
          visited << url
          page = fetch_page(url, first: visited.size == 1)
          break unless page

          yielder << page
          url = next_page_url(page)
        end
      end.lazy
    end

    private

    def build_rules(fields)
      case fields
      when Hash then fields.map { |name, spec| FieldRule.from_config(name, spec) }
      when Array then fields
      else raise ConfigError, "fields must be a Hash or an Array of FieldRule"
      end
    end

    def validate_setup!
      raise ConfigError, "source url is missing" if @url.to_s.strip.empty?
      raise ConfigError, "at least one field must be defined" if @rules.empty?
      raise ConfigError, "max_pages must be >= 1" if @max_pages < 1

      problems = @rules.flat_map { |r| r.validate.map { |msg| "field #{r.name}: #{msg}" } }
      if @item_selector
        msg = FieldRule.selector_error(@item_selector)
        problems << "item_selector: #{msg}" if msg
      end
      if @next_page_selector
        msg = FieldRule.selector_error(@next_page_selector)
        problems << "next_page_selector: #{msg}" if msg
      end
      raise ConfigError, "Invalid parser setup: #{problems.join('; ')}" unless problems.empty?
    end

    def fetch_page(url, first:)
      @logger.info("Fetching #{url}")
      @fetcher.fetch(url)
    rescue NetworkError, ParsingError => e
      raise if first

      @logger.error("Page skipped: #{e.message}")
      @errors << e.message
      nil
    end

    def extract_items(page)
      records = @item_selector ? container_records(page) : column_records(page)
      records.filter_map { |attrs| build_item(attrs, page) }
    end

    def container_records(page)
      nodes = page.doc.css(@item_selector)
      if nodes.empty?
        @logger.warn("No elements match item_selector #{@item_selector.inspect} on #{page.url} " \
                     "(page structure may have changed)")
      end
      page_values = page_scope_values(page)
      item_rules = @rules.select { |r| r.scope == :item }
      nodes.map do |node|
        values = item_rules.to_h { |rule| [rule.name, value_from(node.at_css(rule.selector), rule, page)] }
        page_values.merge(values)
      end
    end

    def column_records(page)
      item_rules = @rules.select { |r| r.scope == :item }
      columns = item_rules.to_h do |rule|
        [rule.name, page.doc.css(rule.selector).map { |el| rule.extract(el, page.url) }]
      end
      anchor = columns[:name] || columns.values.first || []
      @logger.warn("No elements found for field selectors on #{page.url}") if anchor.empty?
      page_values = page_scope_values(page)
      Array.new(anchor.size) { |i| page_values.merge(columns.transform_values { |col| col[i] }) }
    end

    def page_scope_values(page)
      @rules.select { |r| r.scope == :page }.to_h do |rule|
        [rule.name, value_from(page.doc.at_css(rule.selector), rule, page)]
      end
    end

    def value_from(element, rule, page)
      return nil unless element

      rule.extract(element, page.url)
    end

    def build_item(attrs, page)
      missing = @rules.select { |r| r.required? && attrs[r.name].nil? }.map(&:name)
      unless missing.empty?
        @logger.warn("Record skipped on #{page.url}: missing required field(s) #{missing.join(', ')}")
        return nil
      end

      attrs = attrs.dup
      attrs[:category] ||= @default_category
      attrs[:url] ||= fallback_url(page.url, attrs[:name])
      Item.from_h(attrs)
    rescue InvalidItemError => e
      @logger.warn("Record skipped on #{page.url}: #{e.message}")
      nil
    end

    def fallback_url(page_url, name)
      return nil if name.to_s.strip.empty?

      "#{page_url}#item-#{Digest::SHA1.hexdigest(name.to_s)[0, 10]}"
    end

    def next_page_url(page)
      return nil unless @next_page_selector

      href = page.doc.at_css(@next_page_selector)&.[]("href")
      return nil if href.nil? || href.strip.empty?

      URI.join(page.url, href.strip).to_s
    rescue URI::Error
      @logger.warn("Invalid next page link on #{page.url}: #{href.inspect}")
      nil
    end
  end
end
