# frozen_string_literal: true

require "test_helper"

class NormalizersTest < Minitest::Test
  def test_price_variants
    {
      "£51.77" => 51.77, "Â£51.77" => 51.77, "$10.50" => 10.5, "1 234,50 грн" => 1234.5,
      "1,234.50" => 1234.5, "1.234,50" => 1234.5, "1,234" => 1234.0, "12,5" => 12.5, "0" => 0.0
    }.each { |input, expected| assert_in_delta expected, Normalizers.parse_price(input), 0.001, input }
  end

  def test_price_returns_nil_without_digits
    assert_nil Normalizers.parse_price("n/a")
    assert_nil Normalizers.parse_price(nil)
  end

  def test_rating_words_and_digits
    assert_equal 3, Normalizers.apply(:rating, "star-rating Three")
    assert_equal 5, Normalizers.apply("rating", "star-rating FIVE")
    assert_equal 4, Normalizers.apply(:rating, "4 stars")
    assert_nil Normalizers.apply(:rating, "star-rating")
  end

  def test_strip_integer_and_downcase
    assert_equal "In stock", Normalizers.apply(:strip, "\n  In   stock \n")
    assert_equal 22, Normalizers.apply(:integer, "In stock (22 available)")
    assert_equal "abc", Normalizers.apply(:downcase, " ABC ")
  end

  def test_stock_states
    assert_equal true, Normalizers.apply(:stock, "\n  In   stock (22 available) ")
    assert_equal false, Normalizers.apply(:stock, "Out of stock")
    assert_nil Normalizers.apply(:stock, "Coming soon")
    assert_nil Normalizers.apply(:stock, nil)
  end

  def test_proc_and_unknown_normalizer
    assert_equal "X!", Normalizers.apply(->(v) { "#{v}!" }, "X")
    assert_raises(ConfigError) { Normalizers.apply(:nope, "x") }
    assert Normalizers.known?(:price)
    refute Normalizers.known?(:nope)
  end
end
