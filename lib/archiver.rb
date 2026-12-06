# frozen_string_literal: true

require "zip"
require "fileutils"
require "logger"

module WebDataCollector
  module Archiver
    module_function

    def create(zip_path, paths:, logger: nil)
      logger ||= Logger.new(File::NULL)
      target = File.expand_path(zip_path)
      entries = collect_entries(paths, target, logger)
      raise ExportError, "Nothing to archive for #{zip_path}" if entries.empty?

      FileUtils.mkdir_p(File.dirname(target))
      Zip::OutputStream.open(target) do |zip|
        entries.each do |entry_name, file|
          zip.put_next_entry(entry_name)
          File.open(file, "rb") { |io| IO.copy_stream(io, zip) }
        end
      end
      logger.info("Archive #{zip_path}: #{entries.size} file(s)")
      zip_path
    rescue SystemCallError, Zip::Error => e
      raise ExportError, "Cannot create archive #{zip_path}: #{e.message}"
    end

    def collect_entries(paths, target, logger)
      entries = {}
      Array(paths).each do |path|
        if File.file?(path)
          entries[File.basename(path)] = path
        elsif File.directory?(path)
          base = File.dirname(File.expand_path(path))
          Dir.glob(File.join(path, "**", "*")).select { |f| File.file?(f) }.each do |file|
            entries[File.expand_path(file).delete_prefix("#{base}/")] = file
          end
        else
          logger.warn("Archive: #{path} does not exist, skipped")
        end
      end
      entries.reject { |_, file| File.expand_path(file) == target }
    end
  end
end
