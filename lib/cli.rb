# frozen_string_literal: true

require "optparse"

module WebDataCollector
  module CLI
    module_function

    def run(argv, out: $stdout, err: $stderr)
      options = parse(argv, out)
      return 0 if options == :help

      options[:dsl] ? run_dsl(options, out, err) : run_config(options, out, err)
    rescue OptionParser::ParseError => e
      err.puts "Помилка в параметрах: #{e.message}. Довідка: --help."
      2
    rescue DSL::InvalidPipelineError => e
      err.puts "Помилки в описі сценарію:"
      e.errors.each { |msg| err.puts "  - #{msg}" }
      2
    rescue Error => e
      err.puts "Помилка: #{e.message}"
      2
    end

    def parse(argv, out)
      options = { config: "config/settings.yml", dsl: nil }
      parser = OptionParser.new do |o|
        o.banner = "Запуск: ruby main.rb [параметри]"
        o.on("-c", "--config PATH", "Файл YAML (типово config/settings.yml)") { |v| options[:config] = v }
        o.on("-d", "--dsl PATH", "Запустити сценарії з файлу Ruby DSL") { |v| options[:dsl] = v }
        o.on("-h", "--help", "Показати довідку") do
          out.puts o
          return :help
        end
      end
      parser.parse!(argv.dup)
      options
    end

    def run_config(options, out, err)
      config = Configurator.load(options[:config])
      logger = AppLogger.build(file: config.application[:log_file], level: config.application[:log_level], stdout: true)
      begin
        finish(Engine.new(config, logger: logger).run, out, err)
      ensure
        logger.close
      end
    end

    def run_dsl(options, out, err)
      pipelines = DSL.load_file(options[:dsl])
      pipelines.each { |p| DSL::PipelineRunner.new(p).validate! }
      codes = pipelines.map do |pipeline|
        out.puts "Сценарій: #{pipeline.name}"
        logger = AppLogger.build(file: "logs/app.log", level: pipeline.log_level || "info", stdout: true)
        begin
          finish(DSL::PipelineRunner.new(pipeline, logger: logger).run, out, err)
        ensure
          logger.close
        end
      end
      codes.max
    end

    def finish(summary, out, err)
      out.puts
      out.puts summary
      err.puts "Збір перервано. Подробиці в журналі." unless summary.success?
      summary.success? ? 0 : 1
    end
  end
end
