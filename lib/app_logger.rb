# frozen_string_literal: true

require "logger"
require "fileutils"

module WebDataCollector
  module AppLogger
    LEVELS = %w[debug info warn error fatal].freeze

    class MultiIO
      def initialize(*targets) = @targets = targets

      def write(*args) = @targets.each { |t| t.write(*args) }

      def close = @targets.each { |t| t.close unless [$stdout, $stderr].include?(t) }
    end

    def self.build(file: nil, level: "info", stdout: false, io: nil)
      targets = []
      targets << io if io
      targets << $stdout if stdout
      if file
        FileUtils.mkdir_p(File.dirname(file))
        targets << File.open(file, "a").tap { |f| f.sync = true }
      end
      logger = Logger.new(targets.empty? ? File::NULL : MultiIO.new(*targets))
      logger.level = Logger.const_get(level.to_s.upcase)
      logger.formatter = lambda do |severity, time, _prog, msg|
        "#{time.strftime('%Y-%m-%d %H:%M:%S')} [#{severity.ljust(5)}] #{msg}\n"
      end
      logger
    rescue SystemCallError => e
      raise ConfigError, "Cannot open log file #{file.inspect}: #{e.message}"
    end
  end
end
