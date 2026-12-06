# frozen_string_literal: true

module WebDataCollector
  module DSL
    class PipelineRunner
      def initialize(pipeline, logger: nil, fetcher: nil)
        @pipeline = pipeline
        @logger = logger
        @fetcher = fetcher
      end

      def validate!
        errors = @pipeline.errors
        raise InvalidPipelineError, errors unless errors.empty?

        self
      end

      def run
        validate!
        config = Configurator.from_hash(@pipeline.to_config)
        own_logger = @logger.nil?
        logger = @logger || AppLogger.build(file: config.application[:log_file], level: config.application[:log_level])
        logger.warn("Pipeline '#{@pipeline.name}' has neither save_to nor export: results will be discarded") if
          !@pipeline.storage && @pipeline.exports.empty?
        begin
          Engine.new(config, filters: @pipeline.filters, logger: logger, fetcher: @fetcher).run
        ensure
          logger.close if own_logger
        end
      rescue ConfigError => e
        raise InvalidPipelineError, [e.message]
      end
    end
  end
end
