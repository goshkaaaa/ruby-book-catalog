# frozen_string_literal: true

module WebDataCollector
  class ItemCollection
    include Enumerable

    def self.fake(count)
      new((1..count).lazy.map { |i| Item.fake(i) })
    end

    def initialize(items = [])
      @items = []
      add_all(items)
    end

    def add(item)
      unless item.is_a?(Item)
        raise InvalidItemError, "ItemCollection accepts only Item objects, got #{item.class}"
      end

      @items << item
      self
    end
    alias << add

    def add_all(items)
      items.each { |item| add(item) }
      self
    end

    def each(&block)
      return enum_for(:each) { size } unless block

      @items.each(&block)
      self
    end

    def size = @items.size
    alias length size

    def empty? = @items.empty?

    def to_a = @items.dup

    def +(other)
      self.class.new(to_a + other.to_a)
    end

    def ==(other)
      other.is_a?(ItemCollection) && to_a == other.to_a
    end

    def select(&block)
      return enum_for(:select) unless block

      self.class.new(@items.select(&block))
    end
    alias filter select

    def reject(&block)
      return enum_for(:reject) unless block

      self.class.new(@items.reject(&block))
    end

    def find_by(**criteria)
      @items.find { |item| criteria.all? { |key, value| item[key] == value } }
    end

    def where(**criteria)
      select { |item| criteria.all? { |key, value| item[key] == value } }
    end


    def sort_by_attr(attribute, descending: false)
      present, missing = @items.partition { |item| !item[attribute].nil? }
      sorted = present.sort_by do |item|
        value = item[attribute]
        value.is_a?(String) ? value.downcase : value
      end
      sorted.reverse! if descending
      self.class.new(sorted + missing)
    rescue ArgumentError, NoMethodError
      raise InvalidItemError, "Cannot sort by #{attribute.inspect}: values are not comparable"
    end

    def unique_by_url
      self.class.new(@items.uniq(&:url))
    end

    def categories
      filter_map(&:category).uniq.sort
    end

    def price_stats
      prices = filter_map(&:price)
      return nil if prices.empty?

      { count: prices.size, min: prices.min, max: prices.max, average: (prices.sum / prices.size).round(2) }
    end

    def to_export
      @items.map { |item| item.to_h.transform_keys(&:to_s) }
    end

    def inspect
      "#<#{self.class.name} size=#{size}>"
    end
  end
end
