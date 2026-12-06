# frozen_string_literal: true

require "uri"

module WebDataCollector
  module DSL
    class SyntaxError < Error; end

    class InvalidPipelineError < Error
      attr_reader :errors

      def initialize(errors)
        @errors = Array(errors)
        super("Invalid pipeline: #{@errors.join('; ')}")
      end
    end

    class Pipeline
      SUPPORTED_STORAGES = %i[sqlite].freeze
      SOURCE_OPTIONS = %i[timeout delay max_pages user_agent next_page respect_robots].freeze

      attr_reader :name, :source_url, :source_options, :item_selector, :fields, :filters,
                  :storage, :exports, :images, :archive, :log_level

      def initialize(name:, source_url:, source_options:, item_selector:, fields:, filters:, storage:,
                     exports:, images:, archive:, log_level:, definition_errors: [])
        @name = name
        @source_url = source_url
        @source_options = source_options
        @item_selector = item_selector
        @fields = fields.freeze
        @filters = filters.freeze
        @storage = storage
        @exports = exports.freeze
        @images = images
        @archive = archive
        @log_level = log_level
        @definition_errors = definition_errors.freeze
      end

      def valid? = errors.empty?

      def errors
        list = @definition_errors.dup
        list << "pipeline name must not be empty" if name.to_s.strip.empty?
        list.concat(source_errors)
        list.concat(field_errors)
        list.concat(filter_errors)
        list.concat(storage_errors)
        list.concat(export_errors)
        list.concat(extras_errors)
        list
      end

      def to_config
        source = { url: source_url, item_selector: item_selector,
                   fields: fields.to_h { |rule| [rule.name, rule.to_h] } }
        source.merge!(source_options.reject { |k, _| k == :next_page }.compact)
        source[:next_page_selector] = source_options[:next_page] if source_options[:next_page]
        config = { application: { name: name, log_level: log_level }.compact,
                   source: source,
                   output: exports.map { |e| { format: e[:format].to_s, path: e[:path] } } }
        config[:database] = storage ? { enabled: true, adapter: "sqlite" }.merge(storage.slice(:path, :table)) : { enabled: false }
        config[:images] = { enabled: true, directory: images[:directory], threads: images[:threads] }.compact if images
        config[:archive] = { enabled: true, path: archive[:path] } if archive
        config
      end

      private

      def source_errors
        return ["source URL is not defined (use: source \"https://...\")"] if source_url.nil?

        uri = begin
          URI.parse(source_url.to_s)
        rescue URI::InvalidURIError
          nil
        end
        errs = []
        errs << "source URL #{source_url.inspect} is not a valid http(s) URL" unless uri.is_a?(URI::HTTP) && !uri.host.to_s.empty?
        o = source_options
        errs << "timeout must be a positive number" if o[:timeout] && !(o[:timeout].is_a?(Numeric) && o[:timeout].positive?)
        errs << "delay must be >= 0" if o[:delay] && !(o[:delay].is_a?(Numeric) && o[:delay] >= 0)
        errs << "max_pages must be an integer >= 1" if o[:max_pages] && !(o[:max_pages].is_a?(Integer) && o[:max_pages] >= 1)
        if (sel = o[:next_page])
          msg = FieldRule.selector_error(sel)
          errs << "next_page: #{msg}" if msg
        end
        errs
      end

      def field_errors
        errs = []
        errs << "no fields defined (use: extract { field :name, selector: \"...\" })" if fields.empty?
        fields.each { |rule| rule.validate.each { |msg| errs << "field :#{rule.name}: #{msg}" } }
        fields.group_by(&:name).each { |n, rules| errs << "field :#{n} is defined #{rules.size} times" if rules.size > 1 }
        if item_selector
          msg = FieldRule.selector_error(item_selector)
          errs << "extract items: #{msg}" if msg
        end
        errs
      end

      def filter_errors
        known = fields.map(&:name) + [:url]
        filters.filter_map do |f|
          "filter refers to undefined field :#{f.field}" if f.field && !known.include?(f.field)
        end
      end

      def storage_errors
        return [] unless storage

        errs = []
        errs << "unsupported storage #{storage[:type].inspect} (supported: #{SUPPORTED_STORAGES.join(', ')})" unless
          SUPPORTED_STORAGES.include?(storage[:type])
        errs << "save_to: table #{storage[:table].inspect} is not a valid identifier" unless
          storage[:table].to_s.match?(DatabaseConnector::TABLE_PATTERN)
        if storage.key?(:path) && storage[:path].to_s.strip.empty?
          errs << "save_to: path must not be empty"
        end
        errs
      end

      def export_errors
        exports.flat_map do |e|
          errs = []
          errs << "unsupported export format #{e[:format].inspect} (supported: #{Exporters::FORMATS.keys.join(', ')})" unless
            Exporters.supported?(e[:format])
          msg = Exporters.path_error(e[:path])
          errs << "export #{e[:format]}: #{msg}" if msg
          errs
        end
      end

      def extras_errors
        errs = []
        if images
          errs << "download_images: directory must not be empty" if images[:directory].to_s.strip.empty?
          unless images[:threads].nil? || (images[:threads].is_a?(Integer) && images[:threads].between?(1, ImageDownloader::MAX_THREADS))
            errs << "download_images: threads must be an integer between 1 and #{ImageDownloader::MAX_THREADS}"
          end
        end
        if archive
          msg = Exporters.path_error(archive[:path])
          errs << "archive_to: #{msg}" if msg
        end
        errs
      end
    end
  end
end
