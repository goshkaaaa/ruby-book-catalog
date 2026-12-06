# frozen_string_literal: true

module WebDataCollector
  module DSL
    class ExtractBuilder
      attr_reader :fields

      def initialize
        @fields = []
      end

      def field(name, selector: nil, attr: nil, normalize: nil, required: false, scope: :item)
        @fields << FieldRule.new(name, selector: selector, attr: attr, normalize: normalize,
                                       required: required, scope: scope)
      end

      def method_missing(name, *_args, &_block)
        raise SyntaxError, "Unknown keyword '#{name}' inside extract (only `field` is available)"
      end

      def respond_to_missing?(*) = false
    end

    class PipelineBuilder
      def initialize(name)
        @name = name
        @source_url = nil
        @source_options = {}
        @item_selector = nil
        @fields = []
        @filters = []
        @storage = nil
        @exports = []
        @images = nil
        @archive = nil
        @log_level = nil
        @errors = []
      end

      def source(url, **options)
        return @errors << "source is defined more than once" unless @source_url.nil?

        unknown = options.keys - Pipeline::SOURCE_OPTIONS
        @errors << "source: unknown option(s) #{unknown.join(', ')}" unless unknown.empty?
        @source_url = url
        @source_options = options.slice(*Pipeline::SOURCE_OPTIONS)
      end

      def extract(items: nil, &block)
        @errors << "extract needs a block with field definitions" unless block
        @item_selector = items
        return unless block

        extractor = ExtractBuilder.new
        extractor.instance_eval(&block)
        @fields.concat(extractor.fields)
      end

      def filter(field = nil, &block)
        return @errors << "filter#{field ? " :#{field}" : ''} needs a block" unless block

        @filters << ItemFilter.new(field, &block)
      end

      def save_to(type, **options)
        unknown = options.keys - %i[table path]
        @errors << "save_to: unknown option(s) #{unknown.join(', ')}" unless unknown.empty?
        @errors << "save_to is defined more than once" if @storage
        @storage = { type: type.to_s.to_sym, table: options.fetch(:table, "items").to_s }
        @storage[:path] = options[:path] if options.key?(:path)
      end

      def export(format, path: nil)
        @exports << { format: format.to_s.downcase.to_sym, path: path }
      end

      def download_images(to:, threads: 4)
        @images = { directory: to, threads: threads }
      end

      def archive_to(path)
        @archive = { path: path }
      end

      def log_level(level)
        @log_level = level.to_s
      end

      def build
        Pipeline.new(name: @name, source_url: @source_url, source_options: @source_options,
                     item_selector: @item_selector, fields: @fields.dup, filters: @filters.dup,
                     storage: @storage, exports: @exports.dup, images: @images, archive: @archive,
                     log_level: @log_level, definition_errors: @errors.dup)
      end

      def method_missing(name, *_args, &_block)
        raise SyntaxError, "Unknown DSL keyword '#{name}' (available: source, extract, filter, save_to, " \
                           "export, download_images, archive_to, log_level)"
      end

      def respond_to_missing?(*) = false
    end
  end
end
