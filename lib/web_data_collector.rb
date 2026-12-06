# frozen_string_literal: true

require "logger"
require "json"
require "yaml"
require "uri"
require "time"
require "fileutils"

require_relative "errors"
require_relative "normalizers"
require_relative "item"
require_relative "item_collection"
require_relative "field_rule"
require_relative "page_fetcher"
require_relative "simple_website_parser"
require_relative "app_logger"
require_relative "database_connector"
require_relative "exporters"
require_relative "archiver"
require_relative "image_downloader"
require_relative "item_filter"
require_relative "configurator"
require_relative "engine"
require_relative "dsl"
require_relative "cli"

module WebDataCollector
  VERSION = "1.0.0"
end
