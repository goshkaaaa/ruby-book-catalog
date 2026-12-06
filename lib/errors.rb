# frozen_string_literal: true

module WebDataCollector
  class Error < StandardError; end

  class ConfigError < Error; end
  class UnsupportedFormatError < ConfigError; end
  class InvalidItemError < Error; end
  class ParsingError < Error; end

  class NetworkError < Error
    attr_reader :url

    def initialize(message = nil, url: nil)
      super(message)
      @url = url
    end
  end

  class DatabaseError < Error; end
  class ExportError < Error; end
end
