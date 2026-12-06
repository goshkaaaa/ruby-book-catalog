# frozen_string_literal: true

require "test_helper"

class ExportersTest < Minitest::Test
  include TestHelpers

  def collection
    ItemCollection.new([Item.new(name: "A, \"quoted\"", url: "u1", price: 1.5, category: "C", extra: { rating: 4 }),
                        Item.new(name: "B", url: "u2", extra: { stock: "yes" })])
  end

  def test_json
    with_tmpdir do |dir|
      path = Exporters.for(:json).export(collection, File.join(dir, "deep", "a.json"))
      data = JSON.parse(File.read(path))
      assert_equal 2, data.size
      assert_equal "A, \"quoted\"", data[0]["name"]
      assert_equal 4, data[0]["rating"]
    end
  end

  def test_csv_has_union_of_columns_and_escapes
    with_tmpdir do |dir|
      path = Exporters.for("CSV").export(collection, File.join(dir, "a.csv"))
      rows = CSV.read(path, headers: true)
      assert_includes rows.headers, "rating"
      assert_includes rows.headers, "stock"
      assert_equal "A, \"quoted\"", rows[0]["name"]
      assert_equal "yes", rows[1]["stock"]
      assert_nil rows[1]["rating"]
    end
  end

  def test_yaml
    with_tmpdir do |dir|
      path = Exporters.for(:yaml).export(collection, File.join(dir, "a.yml"))
      assert_equal %w[A,\ "quoted" B].size, YAML.load_file(path).size
      assert_equal "u2", YAML.load_file(path)[1]["url"]
    end
  end

  def test_empty_collection_exports_valid_files
    with_tmpdir do |dir|
      assert_equal [], JSON.parse(File.read(Exporters.for(:json).export(ItemCollection.new, File.join(dir, "e.json"))))
      assert_equal 1, CSV.read(Exporters.for(:csv).export(ItemCollection.new, File.join(dir, "e.csv"))).size
    end
  end

  def test_unsupported_format
    assert_raises(UnsupportedFormatError) { Exporters.for(:xml) }
    refute Exporters.supported?(:xml)
    assert_equal "yml", Exporters.extension_for(:yaml)
  end

  def test_invalid_paths
    with_tmpdir do |dir|
      ["", nil, "dir/", "a\0b", dir].each do |bad|
        assert_raises(ExportError, bad.inspect) { Exporters.for(:json).export(collection, bad) }
      end
      File.write(File.join(dir, "file"), "x")
      assert_raises(ExportError) { Exporters.for(:json).export(collection, File.join(dir, "file", "x.json")) }
    end
  end
end
