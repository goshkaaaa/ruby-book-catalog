# frozen_string_literal: true

require "test_helper"

class DatabaseConnectorTest < Minitest::Test
  include TestHelpers

  def setup
    @dir = Dir.mktmpdir("wdc_db")
    @path = File.join(@dir, "nested", "t.sqlite3")
    @db = DatabaseConnector.new(path: @path, table: "items")
  end

  def teardown
    @db.close
    FileUtils.remove_entry(@dir)
  end

  def items = ItemCollection.new([Item.new(name: "A", url: "u1", price: 1.5, extra: { rating: 2 }),
                                  Item.new(name: "B", url: "u2", category: "Cat")])

  def test_creates_database_directory_and_table
    assert File.exist?(@path)
    assert_equal 0, @db.count
  end

  def test_save_and_read_back_with_extra
    result = @db.save_all(items)
    assert_equal [2, 0], [result.inserted, result.updated]
    assert_equal 2, @db.count
    a = @db.find_by_url("u1")
    assert_equal "A", a.name
    assert_in_delta 1.5, a.price
    assert_equal 2, a[:rating]
    assert_equal %w[u1 u2], @db.all.map(&:url)
    assert @db.exists?("u2")
    refute @db.exists?("nope")
    assert_nil @db.find_by_url("nope")
  end

  def test_resaving_does_not_create_duplicates_but_updates
    @db.save_all(items)
    changed = ItemCollection.new([Item.new(name: "A changed", url: "u1", price: 9)])
    result = @db.save_all(changed)
    assert_equal [0, 1], [result.inserted, result.updated]
    assert_equal 2, @db.count
    assert_equal "A changed", @db.find_by_url("u1").name
  end

  def test_duplicates_inside_one_batch_are_merged
    dup = ItemCollection.new([Item.new(name: "A", url: "u1"), Item.new(name: "A2", url: "u1")])
    result = @db.save_all(dup)
    assert_equal [1, 1], [result.inserted, result.updated]
    assert_equal 1, @db.count
  end

  def test_sql_injection_is_neutralised_by_bound_parameters
    evil = Item.new(name: "x'); DROP TABLE items; --", url: "u'; DELETE FROM items; --", category: "' OR '1'='1")
    @db.save_all(items)
    @db.save(evil)
    assert_equal 3, @db.count
    assert_equal evil.name, @db.find_by_url(evil.url).name
    assert_nil @db.find_by_url("' OR '1'='1")
  end

  def test_invalid_table_name_is_rejected
    ["items; DROP TABLE x", "1abc", "", "a b", nil].each do |name|
      assert_raises(DatabaseError, name.inspect) { DatabaseConnector.new(path: @path, table: name) }
    end
  end

  def test_unopenable_database_raises_database_error
    assert_raises(DatabaseError) { DatabaseConnector.new(path: @dir, table: "items") } # a directory
  end

  def test_operations_after_close_raise_database_error
    @db.close
    assert_raises(DatabaseError) { @db.count }
    assert_raises(DatabaseError) { @db.save_all(items) }
  end

  def test_failed_batch_is_rolled_back
    broken = ItemCollection.new([Item.new(name: "ok", url: "r1")])
    # (no Minitest `stub`: minitest/mock is not bundled with Minitest 6)
    @db.define_singleton_method(:exists?) { |_url| raise SQLite3::SQLException, "boom" }
    assert_raises(DatabaseError) { @db.save_all(broken) }
    assert_equal 0, @db.count
  end

  def test_each_item_streams_lazily_and_early_stop_keeps_connection_usable
    @db.save_all(ItemCollection.fake(50))
    stream = @db.each_item
    assert_kind_of Enumerator, stream
    assert_equal ["Sample item 1"], stream.lazy.map(&:name).first(1)
    assert_equal 50, @db.count                      # connection still fine after stopping early
    @db.save(Item.new(name: "late", url: "late"))   # ...and writable (no dangling statement)
    assert_equal 51, @db.count
    assert_equal 51, @db.all.size
  end

  def test_clear
    @db.save_all(items)
    @db.clear!
    assert_equal 0, @db.count
  end

  def test_data_survives_reopening
    @db.save_all(items)
    @db.close
    again = DatabaseConnector.new(path: @path, table: "items")
    assert_equal 2, again.count
    again.close
  end
end
