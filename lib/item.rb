# frozen_string_literal: true

require "time"
require "json"

module WebDataCollector
  class Item
    include Comparable

    CORE_ATTRIBUTES = %i[name price category url image_url].freeze

    attr_reader(*CORE_ATTRIBUTES, :extra, :scraped_at)

    def initialize(name:, url:, price: nil, category: nil, image_url: nil, extra: {}, scraped_at: nil)
      @name = clean(name)
      @url = clean(url)
      @category = clean(category)
      @image_url = clean(image_url)
      @price = coerce_price(price)
      @extra = (extra || {}).to_h.transform_keys(&:to_sym)
      @scraped_at = coerce_time(scraped_at)
      validate!
    end

    def self.from_h(hash)
      h = hash.to_h.transform_keys(&:to_sym)
      core_keys = CORE_ATTRIBUTES + %i[extra scraped_at]
      extra = (h[:extra] || {}).to_h.transform_keys(&:to_sym)
      extra = extra.merge(h.reject { |k, _| core_keys.include?(k) })
      new(name: h[:name], url: h[:url], price: h[:price], category: h[:category],
          image_url: h[:image_url], extra: extra, scraped_at: h[:scraped_at])
    end

    def self.fake(index = 0, rng: Random.new(index))
      categories = %w[Travel Poetry Fiction History Science]
      new(name: "Sample item #{index}", url: "https://example.com/items/#{index}",
          price: (rng.rand * 100).round(2), category: categories[rng.rand(categories.size)],
          image_url: "https://example.com/img/#{index}.png", extra: { rating: rng.rand(1..5) })
    end

    # Read any attribute (core or extra) by name.
    def [](key)
      key = key.to_sym
      if CORE_ATTRIBUTES.include?(key)
        public_send(key)
      else
        key == :scraped_at ? scraped_at : extra[key]
      end
    end

    def to_h
      core = CORE_ATTRIBUTES.to_h { |k| [k, public_send(k)] }
      core.merge(extra.reject { |k, _| core.key?(k) }).merge(scraped_at: scraped_at.iso8601)
    end

    def to_json(*args) = to_h.to_json(*args)

    def to_s
      price_text = price ? format("%.2f", price) : "n/a"
      "#{name} | #{price_text} | #{category || '-'} | #{url}"
    end

    def inspect
      "#<#{self.class.name} name=#{name.inspect} price=#{price.inspect} category=#{category.inspect} url=#{url.inspect}>"
    end

    def <=>(other)
      return nil unless other.is_a?(Item)

      sort_key <=> other.sort_key
    end

    def ==(other)
      other.is_a?(Item) && url == other.url
    end
    alias eql? ==

    def hash = url.hash

    protected

    def sort_key
      [price ? 0 : 1, price || 0.0, name.downcase, url]
    end

    private

    def clean(value)
      return nil if value.nil?

      text = value.to_s.strip
      text.empty? ? nil : text
    end

    def coerce_price(value)
      return nil if value.nil? || value.to_s.strip.empty?

      result = Normalizers.parse_price(value)
      raise InvalidItemError, "Invalid price: #{value.inspect}" if result.nil?

      result
    end

    def coerce_time(value)
      case value
      when nil then Time.now
      when Time then value
      else Time.parse(value.to_s)
      end
    rescue ArgumentError
      raise InvalidItemError, "Invalid scraped_at: #{value.inspect}"
    end

    def validate!
      raise InvalidItemError, "Item name must not be empty" if name.nil?
      raise InvalidItemError, "Item url must not be empty" if url.nil?
    end
  end
end
