# frozen_string_literal: true

module WebDataCollector
  module Normalizers
    RATING_WORDS = { "one" => 1, "two" => 2, "three" => 3, "four" => 4, "five" => 5 }.freeze

    REGISTRY = {
      strip: ->(v) { v.to_s.gsub(/\s+/, " ").strip },
      downcase: ->(v) { v.to_s.strip.downcase },
      stock: lambda { |v|
        case v.to_s.gsub(/\s+/, " ").strip.downcase
        when /\Ain stock(?: \(\d+ available\))?\z/ then true
        when "out of stock" then false
        end
      },
      integer: lambda { |v|
        digits = v.to_s[/-?\d[\d ]*/]
        digits ? digits.delete(" ").to_i : nil
      },
      price: ->(v) { Normalizers.parse_price(v) },
      rating: lambda { |v|
        text = v.to_s.downcase
        word = text[/\b(one|two|three|four|five)\b/, 1]
        word ? RATING_WORDS[word] : text[/\d/]&.to_i
      }
    }.freeze

    module_function

    def known?(spec)
      spec.is_a?(Proc) || REGISTRY.key?(spec.to_s.to_sym)
    end

    def apply(spec, value)
      return value if spec.nil?
      return spec.call(value) if spec.respond_to?(:call)

      fn = REGISTRY[spec.to_s.to_sym] or raise ConfigError, "Unknown normalizer: #{spec.inspect}"
      fn.call(value)
    end

    def parse_price(value)
      return value.to_f if value.is_a?(Numeric)

      s = value.to_s.gsub(/[^\d.,-]/, "")
      return nil unless s.match?(/\d/)

      if s.include?(",") && s.include?(".")
        s = s.rindex(",") > s.rindex(".") ? s.delete(".").tr(",", ".") : s.delete(",")
      elsif s.include?(",")
        s = s.match?(/\A-?\d{1,3}(,\d{3})+\z/) ? s.delete(",") : s.tr(",", ".")
      end
      Float(s)
    rescue ArgumentError
      nil
    end
  end
end
