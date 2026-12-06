# frozen_string_literal: true

require_relative "dsl/pipeline"
require_relative "dsl/builder"
require_relative "dsl/pipeline_runner"

module WebDataCollector
  module DSL
    REGISTRY_KEY = :wdc_dsl_registry

    module Methods
      def pipeline(name, &block) = DSL.pipeline(name, &block)
    end

    module_function

    def pipeline(name, &block)
      raise SyntaxError, "pipeline '#{name}' needs a block" unless block

      builder = PipelineBuilder.new(name)
      builder.instance_eval(&block)
      pipeline = builder.build
      Thread.current[REGISTRY_KEY]&.push(pipeline)
      pipeline
    end

    def load_file(path)
      unless File.file?(path) && File.extname(path) == ".rb"
        raise SyntaxError, "DSL file not found or not a .rb file: #{path}"
      end

      TOPLEVEL_BINDING.receiver.extend(Methods)
      previous = Thread.current[REGISTRY_KEY]
      Thread.current[REGISTRY_KEY] = registry = []
      begin
        Kernel.load(File.expand_path(path))
      rescue ::SyntaxError, StandardError => e
        raise e if e.is_a?(Error)

        raise SyntaxError, "Error in DSL file #{path}: #{e.class}: #{e.message.lines.first.to_s.strip}"
      ensure
        Thread.current[REGISTRY_KEY] = previous
      end
      raise SyntaxError, "#{path} does not define any pipeline" if registry.empty?

      registry
    end
  end
end
