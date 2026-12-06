# frozen_string_literal: true

require "nokogiri"
require "uri"

module WebDataCollector
  class FieldRule
    SCOPES = %i[item page].freeze
    OPTION_KEYS = %i[selector attr normalize required scope].freeze
    URL_ATTRIBUTES = %w[href src].freeze
    NAME_PATTERN = /\A[a-z_][a-z0-9_]*\z/i

    attr_reader :name, :selector, :attr, :normalize, :scope

    def initialize(name, selector: nil, attr: nil, normalize: nil, required: false, scope: :item)
      @name = name.to_s.strip.to_sym
      @selector = selector
      @attr = attr&.to_s
      @normalize = normalize.is_a?(Proc) || normalize.nil? ? normalize : normalize.to_s.to_sym
      @required = required
      @scope = scope.to_s.to_sym
    end

    def self.from_config(name, spec)
      options = spec.is_a?(String) ? { selector: spec } : spec
      raise ConfigError, "field #{name}: must be a selector string or a mapping" unless options.is_a?(Hash)

      options = options.transform_keys(&:to_sym)
      unknown = options.keys - OPTION_KEYS
      raise ConfigError, "field #{name}: unknown option(s) #{unknown.join(', ')}" unless unknown.empty?

      new(name, **options)
    end

    def self.selector_error(selector)
      return "selector is missing" unless selector.is_a?(String) && !selector.strip.empty?

      Nokogiri::XML::Document.new.css(selector)
      nil
    rescue StandardError => e
      "selector #{selector.inspect} is not valid CSS (#{e.message.lines.first.to_s.strip})"
    end

    def required? = @required

    def validate
      errors = []
      errors << "name must be a valid identifier (letters, digits, _)" unless name.to_s.match?(NAME_PATTERN)
      selector_problem = self.class.selector_error(selector)
      errors << selector_problem if selector_problem
      errors << "attr must be a non-empty attribute name" if !attr.nil? && !attr.match?(/\A[\w:-]+\z/)
      errors << "scope must be one of #{SCOPES.join(', ')}" unless SCOPES.include?(scope)
      errors << "unknown normalizer #{normalize.inspect}" if normalize && !Normalizers.known?(normalize)
      errors << "required must be true or false" unless [true, false].include?(@required)
      errors
    end

    def to_h
      { selector: selector, attr: attr, normalize: normalize, required: required?, scope: scope }.compact
    end

    def extract(element, base_url)
      raw = attr ? element[attr] : element.text
      return nil if raw.nil?

      value = attr ? raw.to_s.strip : raw.to_s.gsub(/\s+/, " ").strip
      value = absolutize(value, base_url) if URL_ATTRIBUTES.include?(attr) && !value.empty?
      value = Normalizers.apply(normalize, value) if normalize
      value.is_a?(String) && value.empty? ? nil : value
    end

    private

    def absolutize(value, base_url)
      URI.join(base_url, value).to_s
    rescue URI::Error
      value
    end
  end
end
