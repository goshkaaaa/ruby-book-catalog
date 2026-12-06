# frozen_string_literal: true

module WebDataCollector
  class ItemFilter
    attr_reader :field

    def initialize(field = nil, &block)
      raise ArgumentError, "a filter needs a block" unless block

      @field = field&.to_sym
      @block = block
    end

    def match?(item, logger = nil)
      !!@block.call(field ? item[field] : item)
    rescue StandardError => e
      logger&.warn("Filter on #{field || 'item'} raised #{e.class}: #{e.message}; item #{item.url} rejected")
      false
    end
  end
end
