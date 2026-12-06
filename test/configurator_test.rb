# frozen_string_literal: true

require "test_helper"

class ConfiguratorTest < Minitest::Test
  include TestHelpers

  def valid
    {
      source: { url: "https://example.com/x", fields: { name: ".t", price: { selector: ".p", normalize: "price" } } }
    }
  end

  def write_yaml(dir, content)
    path = File.join(dir, "s.yml")
    File.write(path, content)
    path
  end

  def test_defaults_are_applied
    c = Configurator.from_hash(valid)
    assert_equal 15, c.source[:timeout]
    assert_equal "items", c.database[:table]
    assert_equal "info", c.application[:log_level]
    assert_equal [{ format: "json", directory: "output", filename: "items", path: "output/items.json" }], c.outputs
    refute c.images[:enabled]
  end

  def test_project_settings_file_is_valid
    c = Configurator.load(File.expand_path("../config/settings.yml", __dir__))
    assert_equal "historical_fiction_catalog", c.application[:name]
    assert_equal 7, c.source[:fields].size
    assert_equal "output/historical_fiction_catalog.json", c.outputs.first[:path]
    assert_equal "sqlite", c.dig(:database, :adapter)
  end

  def test_loads_yaml_with_string_keys
    with_tmpdir do |dir|
      path = write_yaml(dir, "source:\n  url: 'https://e.com'\n  fields:\n    name: h1\n")
      assert_equal "h1", Configurator.load(path).source[:fields][:name]
    end
  end

  def test_missing_file_and_bad_yaml
    assert_raises(ConfigError) { Configurator.load("/no/such/file.yml") }
    with_tmpdir do |dir|
      assert_raises(ConfigError) { Configurator.load(write_yaml(dir, "a: [unclosed")) }
      assert_raises(ConfigError) { Configurator.load(write_yaml(dir, "- just\n- a list\n")) }
    end
  end

  def test_all_required_problems_are_reported_together
    err = assert_raises(ConfigError) { Configurator.from_hash({}) }
    assert_match(/source\.url is required/, err.message)
    assert_match(/source\.fields/, err.message)
  end

  def test_invalid_values
    bad = {
      application: { log_level: "loud" },
      source: { url: "ftp://x", timeout: -1, delay: -2, max_pages: 0, item_selector: "div[[",
                fields: { name: { selector: "", normalize: "nope" }, other: { selector: "a", wat: 1 } } },
      database: { adapter: "mysql", table: "a;b" },
      output: { format: "xml" }
    }
    msg = assert_raises(ConfigError) { Configurator.from_hash(bad) }.message
    ["log_level", "valid http(s) URL", "timeout", "delay", "max_pages", "item_selector",
     "fields.name", "unknown normalizer", "unknown option", "adapter", "table", "not supported"].each do |part|
      assert_includes msg, part
    end
  end

  def test_output_list_and_explicit_path
    c = Configurator.from_hash(valid.merge(output: [{ format: "csv", path: "a/b.csv" }, { format: "yaml" }]))
    assert_equal ["a/b.csv", "output/items.yml"], c.outputs.map { |o| o[:path] }
    assert_raises(ConfigError) { Configurator.from_hash(valid.merge(output: [{ format: "json", path: "dir/" }])) }
    assert_raises(ConfigError) { Configurator.from_hash(valid.merge(output: "json")) }
  end

  def test_environment_interpolation
    ENV["WDC_TEST_HOST"] = "shop.test"
    c = Configurator.from_hash(valid.merge(source: valid[:source].merge(url: "https://${WDC_TEST_HOST}/p?k=${WDC_UNSET:-dflt}")))
    assert_equal "https://shop.test/p?k=dflt", c.source[:url]
    assert_raises(ConfigError) do
      Configurator.from_hash(valid.merge(source: valid[:source].merge(url: "https://${WDC_DEFINITELY_UNSET}/")))
    end
  ensure
    ENV.delete("WDC_TEST_HOST")
  end

  def test_images_and_archive_validation
    assert_raises(ConfigError) { Configurator.from_hash(valid.merge(images: { enabled: true, threads: 99 })) }
    assert_raises(ConfigError) { Configurator.from_hash(valid.merge(archive: { enabled: true, path: "" })) }
    assert Configurator.from_hash(valid.merge(images: { enabled: true, threads: 3 }, archive: { enabled: true })).archive[:enabled]
  end
end
