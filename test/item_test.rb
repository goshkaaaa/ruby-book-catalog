# frozen_string_literal: true

require "test_helper"

class ItemTest < Minitest::Test
  def item(**attrs)
    Item.new(**{ name: " Book  ", url: "https://x.test/1", price: "£12.50", category: "Travel" }.merge(attrs))
  end

  def test_attributes_are_cleaned_and_price_is_float
    i = item
    assert_equal "Book", i.name
    assert_in_delta 12.5, i.price
    assert_equal "Travel", i.category
    assert_instance_of Time, i.scraped_at
  end

  def test_name_and_url_are_required
    assert_raises(InvalidItemError) { item(name: "  ") }
    assert_raises(InvalidItemError) { item(url: nil) }
  end

  def test_invalid_price_is_rejected_but_nil_is_allowed
    assert_raises(InvalidItemError) { item(price: "free!") }
    assert_nil item(price: nil).price
  end

  def test_from_h_moves_unknown_keys_to_extra
    i = Item.from_h("name" => "A", "url" => "u", "rating" => 4, "extra" => { "stock" => "yes" })
    assert_equal 4, i[:rating]
    assert_equal "yes", i[:stock]
    assert_equal({ rating: 4, stock: "yes" }, i.extra)
  end

  def test_to_h_flattens_extra_and_round_trips
    i = item(extra: { rating: 3 })
    h = i.to_h
    assert_equal 3, h[:rating]
    assert_equal i, Item.from_h(h)
    assert_equal i.scraped_at.iso8601, Item.from_h(h).scraped_at.iso8601
  end

  def test_extra_cannot_override_core_attributes_in_to_h
    assert_equal "Book", item(extra: { name: "hacked" }).to_h[:name]
  end

  def test_equality_is_by_url_and_ordering_by_price
    cheap = item(url: "u1", price: 1)
    pricey = item(url: "u2", price: 9)
    assert_equal cheap, item(url: "u1", price: 99)
    refute_equal cheap, pricey
    assert_operator cheap, :<, pricey
    assert_equal [cheap, pricey], [pricey, cheap].sort
    assert_equal 1, [cheap, cheap.dup].uniq.size
  end

  def test_items_without_price_sort_last
    no_price = item(url: "u3", price: nil)
    assert_equal no_price, [no_price, item(url: "u4", price: 5)].max
  end

  def test_string_and_inspect_representations
    i = item
    assert_includes i.to_s, "12.50"
    assert_includes i.inspect, "Item"
    assert_includes i.inspect, "https://x.test/1"
    assert_equal "Book", JSON.parse(i.to_json)["name"]
  end

  def test_fake_is_deterministic
    assert_equal Item.fake(3).to_h.except(:scraped_at), Item.fake(3).to_h.except(:scraped_at)
  end
end
