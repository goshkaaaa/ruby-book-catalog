# frozen_string_literal: true

require "test_helper"

class ItemCollectionTest < Minitest::Test
  def setup
    @a = Item.new(name: "Alpha", url: "a", price: 30, category: "Travel", extra: { rating: 3 })
    @b = Item.new(name: "beta", url: "b", price: 10, category: "Poetry")
    @c = Item.new(name: "Gamma", url: "c", price: nil, category: "Travel")
    @col = ItemCollection.new([@a, @b, @c])
  end

  def test_add_size_and_each
    col = ItemCollection.new
    assert col.empty?
    col << @a
    col.add(@b).add_all([@c])
    assert_equal 3, col.size
    assert_equal %w[a b c], col.map(&:url)
    assert_equal 3, col.each.size
  end

  def test_rejects_non_items
    assert_raises(InvalidItemError) { ItemCollection.new << "string" }
    assert_raises(InvalidItemError) { ItemCollection.new([@a, nil]) }
  end

  def test_select_and_reject_return_collections
    travel = @col.select { |i| i.category == "Travel" }
    assert_instance_of ItemCollection, travel
    assert_equal 2, travel.size
    assert_instance_of ItemCollection, @col.reject { |i| i.price.nil? }
    assert_equal 1, @col.filter { |i| i.price.to_f > 20 }.size
  end

  def test_find_and_where
    assert_equal @b, @col.find_by(name: "beta")
    assert_equal @a, @col.find_by(rating: 3)
    assert_nil @col.find_by(name: "zzz")
    assert_equal [@a, @c], @col.where(category: "Travel").to_a
    assert_equal @a, @col.find { |i| i.price == 30 } # Enumerable
  end

  def test_sort_by_attr_puts_nil_last
    assert_equal %w[b a c], @col.sort_by_attr(:price).map(&:url)
    assert_equal %w[a b c], @col.sort_by_attr(:price, descending: true).map(&:url)
    assert_equal %w[a b c], @col.sort_by_attr(:name).map(&:url) # case-insensitive
  end

  def test_sort_by_incomparable_values_raises
    mixed = ItemCollection.new([Item.new(name: "x", url: "1", extra: { v: 1 }), Item.new(name: "y", url: "2", extra: { v: "s" })])
    assert_raises(InvalidItemError) { mixed.sort_by_attr(:v) }
  end

  def test_unique_categories_stats_and_export
    dup = ItemCollection.new([@a, @a, @b])
    assert_equal 2, dup.unique_by_url.size
    assert_equal %w[Poetry Travel], @col.categories
    stats = @col.price_stats
    assert_equal({ count: 2, min: 10.0, max: 30.0, average: 20.0 }, stats)
    export = @col.to_export
    assert_equal 3, export.size
    assert_equal "Alpha", export.first["name"]
    assert_equal 3, export.first["rating"]
  end

  def test_empty_collection_is_handled
    empty = ItemCollection.new
    assert_nil empty.price_stats
    assert_equal [], empty.to_export
    assert_equal [], empty.categories
    assert_empty empty.sort_by_attr(:price)
    assert_nil empty.find_by(name: "x")
  end

  def test_plus_equality_and_fake
    assert_equal 6, (@col + @col).size
    assert_equal @col, ItemCollection.new([@a, @b, @c])
    assert_equal 5, ItemCollection.fake(5).size
    assert_equal 3, ItemCollection.new((1..3).lazy.map { |i| Item.fake(i) }).size # accepts lazy sources
  end
end
