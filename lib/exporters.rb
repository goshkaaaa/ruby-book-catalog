# frozen_string_literal: true

require "json"
require "csv"
require "yaml"
require "fileutils"

module WebDataCollector
  module Exporters
    class Base
      def self.extension = raise(NotImplementedError)

      def export(collection, path)
        error = Exporters.path_error(path)
        raise ExportError, "Invalid output path #{path.inspect}: #{error}" if error

        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, render(collection.to_export))
        path
      rescue SystemCallError => e
        raise ExportError, "Cannot write #{path}: #{e.message}"
      end

      private

      def render(_records) = raise(NotImplementedError)
    end

    class JsonExporter < Base
      def self.extension = "json"

      private

      def render(records) = JSON.pretty_generate(records)
    end

    class CsvExporter < Base
      def self.extension = "csv"

      private

      def render(records)
        headers = records.flat_map(&:keys).uniq
        CSV.generate do |csv|
          csv << headers
          records.each { |record| csv << headers.map { |h| record[h] } }
        end
      end
    end

    class YamlExporter < Base
      def self.extension = "yml"

      private

      def render(records) = records.to_yaml
    end

    FORMATS = { json: JsonExporter, csv: CsvExporter, yaml: YamlExporter }.freeze

    module_function

    def supported?(format)
      FORMATS.key?(format.to_s.downcase.to_sym)
    end

    def for(format)
      klass = FORMATS[format.to_s.downcase.to_sym]
      raise UnsupportedFormatError, "Unsupported export format #{format.inspect} " \
                                    "(supported: #{FORMATS.keys.join(', ')})" unless klass

      klass.new
    end

    def extension_for(format)
      FORMATS.fetch(format.to_s.downcase.to_sym).extension
    end

    def path_error(path)
      return "path must be a non-empty string" unless path.is_a?(String) && !path.strip.empty?
      return "path contains a NUL character" if path.include?("\0")
      return "path points to a directory" if path.end_with?("/") || File.directory?(path)

      parent = File.dirname(path)
      return "parent #{parent} exists but is not a directory" if File.exist?(parent) && !File.directory?(parent)

      nil
    end
  end
end
