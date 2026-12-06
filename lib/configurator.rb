# frozen_string_literal: true

require "yaml"
require "uri"

module WebDataCollector
  class Configurator
    DEFAULTS = {
      application: { name: "web_data_collector", log_level: "info", log_file: "logs/app.log" },
      source: { timeout: 15, delay: 0, max_pages: 1, respect_robots: true,
                user_agent: MechanizeFetcher::DEFAULT_USER_AGENT },
      database: { enabled: true, adapter: "sqlite", path: "data/items.sqlite3", table: "items" },
      images: { enabled: false, directory: "output/images", threads: 4 },
      archive: { enabled: false, path: "output/export.zip" }
    }.freeze

    DEFAULT_OUTPUT = { format: "json", directory: "output", filename: "items" }.freeze
    ENV_PATTERN = /\$\{([A-Za-z_][A-Za-z0-9_]*)(?::-([^}]*))?\}/

    attr_reader :application, :source, :database, :images, :archive, :outputs

    def self.load(path)
      raise ConfigError, "Configuration file not found: #{path}" unless File.file?(path)

      raw = YAML.safe_load(File.read(path), permitted_classes: [Symbol], aliases: true)
      raise ConfigError, "#{path}: top level must be a mapping" unless raw.is_a?(Hash)

      from_hash(raw)
    rescue Psych::Exception => e
      raise ConfigError, "#{path}: invalid YAML (#{e.message})"
    end

    def self.from_hash(raw)
      new(raw)
    end

    def initialize(raw)
      raise ConfigError, "Configuration must be a mapping" unless raw.is_a?(Hash)

      data = interpolate(deep_symbolize(raw))
      @application = merge_section(:application, data)
      @source = merge_section(:source, data)
      @database = merge_section(:database, data)
      @images = merge_section(:images, data)
      @archive = merge_section(:archive, data)
      @outputs = build_outputs(data[:output])
      validate!
      freeze
    end

    def to_h
      { application: application, source: source, database: database, images: images,
        archive: archive, outputs: outputs }
    end

    def dig(*keys) = to_h.dig(*keys)

    private

    def merge_section(name, data)
      section = data.fetch(name, {})
      raise ConfigError, "Section '#{name}' must be a mapping" unless section.is_a?(Hash)

      DEFAULTS.fetch(name).merge(section)
    end

    def build_outputs(raw)
      entries = case raw
                when nil then [{}]
                when Hash then [raw]
                when Array then raw
                else raise ConfigError, "Section 'output' must be a mapping or a list"
                end
      entries.map do |entry|
        raise ConfigError, "Every 'output' entry must be a mapping" unless entry.is_a?(Hash)

        out = DEFAULT_OUTPUT.merge(entry)
        out[:format] = out[:format].to_s.downcase
        if out[:path].nil? && Exporters.supported?(out[:format])
          out[:path] = File.join(out[:directory].to_s, "#{out[:filename]}.#{Exporters.extension_for(out[:format])}")
        end
        out
      end
    end

    def validate!
      errors = []
      validate_application(errors)
      validate_source(errors)
      validate_database(errors)
      validate_outputs(errors)
      validate_extras(errors)
      raise ConfigError, "Invalid configuration: #{errors.join('; ')}" unless errors.empty?
    end

    def validate_application(errors)
      level = application[:log_level].to_s.downcase
      errors << "application.log_level must be one of #{AppLogger::LEVELS.join(', ')}" unless AppLogger::LEVELS.include?(level)
    end

    def validate_source(errors)
      url = source[:url]
      if url.to_s.strip.empty?
        errors << "source.url is required"
      else
        uri = begin
          URI.parse(url.to_s)
        rescue URI::InvalidURIError
          nil
        end
        errors << "source.url must be a valid http(s) URL" unless uri.is_a?(URI::HTTP) && !uri.host.to_s.empty?
      end
      errors << "source.timeout must be a positive number" unless source[:timeout].is_a?(Numeric) && source[:timeout].positive?
      errors << "source.delay must be >= 0" unless source[:delay].is_a?(Numeric) && source[:delay] >= 0
      errors << "source.max_pages must be an integer >= 1" unless source[:max_pages].is_a?(Integer) && source[:max_pages] >= 1
      [[:item_selector, "source.item_selector"], [:next_page_selector, "source.next_page_selector"]].each do |key, label|
        next if source[key].nil?

        msg = FieldRule.selector_error(source[key])
        errors << "#{label}: #{msg}" if msg
      end
      validate_fields(errors)
    end

    def validate_fields(errors)
      fields = source[:fields]
      if !fields.is_a?(Hash) || fields.empty?
        errors << "source.fields must define at least one field"
        return
      end
      fields.each do |name, spec|
        begin
          problems = FieldRule.from_config(name, spec).validate
        rescue ConfigError => e
          problems = [e.message.sub(/\Afield #{Regexp.escape(name.to_s)}: /, "")]
        end
        problems.each { |msg| errors << "source.fields.#{name}: #{msg}" }
      end
    end

    def validate_database(errors)
      return unless database[:enabled]

      errors << "database.adapter must be 'sqlite'" unless database[:adapter].to_s == "sqlite"
      errors << "database.path is required" if database[:path].to_s.strip.empty?
      unless database[:table].to_s.match?(DatabaseConnector::TABLE_PATTERN)
        errors << "database.table must be a valid identifier (letters, digits, _)"
      end
    end

    def validate_outputs(errors)
      outputs.each_with_index do |out, i|
        label = "output[#{i}]"
        unless Exporters.supported?(out[:format])
          errors << "#{label}.format #{out[:format].inspect} is not supported (#{Exporters::FORMATS.keys.join(', ')})"
          next
        end
        problem = Exporters.path_error(out[:path])
        errors << "#{label}.path: #{problem}" if problem
      end
    end

    def validate_extras(errors)
      if images[:enabled]
        errors << "images.directory is required" if images[:directory].to_s.strip.empty?
        errors << "images.threads must be an integer between 1 and #{ImageDownloader::MAX_THREADS}" unless
          images[:threads].is_a?(Integer) && images[:threads].between?(1, ImageDownloader::MAX_THREADS)
      end
      return unless archive[:enabled]

      problem = Exporters.path_error(archive[:path])
      errors << "archive.path: #{problem}" if problem
    end

    def deep_symbolize(obj)
      case obj
      when Hash then obj.to_h { |k, v| [k.to_sym, deep_symbolize(v)] }
      when Array then obj.map { |v| deep_symbolize(v) }
      else obj
      end
    end

    def interpolate(obj)
      case obj
      when Hash then obj.transform_values { |v| interpolate(v) }
      when Array then obj.map { |v| interpolate(v) }
      when String
        obj.gsub(ENV_PATTERN) do
          ENV.fetch(Regexp.last_match(1)) do
            Regexp.last_match(2) || raise(ConfigError, "Environment variable #{Regexp.last_match(1)} is not set")
          end
        end
      else obj
      end
    end
  end
end
