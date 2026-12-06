# frozen_string_literal: true

require "test_helper"

class DslTest < Minitest::Test
  include TestHelpers

  def build(&block) = DSL.pipeline("Test pipeline", &block)

  def full
    build do
      source "https://example.com/products", timeout: 10, delay: 0.5, max_pages: 2, next_page: "a.next"
      extract items: ".product" do
        field :name, selector: ".title", required: true
        field :price, selector: ".price", normalize: :price
        field :link, selector: "a", attr: "href"
        field :category, selector: "h1", scope: :page
      end
      filter(:price) { |v| v.to_s.to_f > 0 }
      filter { |item| item.name.size > 1 }
      save_to :sqlite, table: "products", path: "data/p.sqlite3"
      export :json, path: "output/p.json"
      export :csv, path: "output/p.csv"
      download_images to: "output/img", threads: 2
      archive_to "output/p.zip"
      log_level :debug
    end
  end

  # --- building / storing the configuration ----------------------------------------

  def test_all_parameters_are_stored
    p = full
    assert_equal "Test pipeline", p.name
    assert_equal "https://example.com/products", p.source_url
    assert_equal({ timeout: 10, delay: 0.5, max_pages: 2, next_page: "a.next" }, p.source_options)
    assert_equal ".product", p.item_selector
    assert_equal %i[name price link category], p.fields.map(&:name)
    assert p.fields.first.required?
    assert_equal :page, p.fields.last.scope
    assert_equal :price, p.fields[1].normalize
    assert_equal "href", p.fields[2].attr
    assert_equal 2, p.filters.size
    assert_equal({ type: :sqlite, table: "products", path: "data/p.sqlite3" }, p.storage)
    assert_equal [{ format: :json, path: "output/p.json" }, { format: :csv, path: "output/p.csv" }], p.exports
    assert_equal({ directory: "output/img", threads: 2 }, p.images)
    assert_equal({ path: "output/p.zip" }, p.archive)
    assert_equal "debug", p.log_level
    assert_empty p.errors
    assert p.valid?
  end

  def test_pipeline_object_is_immutable_description
    p = full
    assert_predicate p.fields, :frozen?
    assert_predicate p.exports, :frozen?
  end

  def test_to_config_is_accepted_by_configurator
    config = Configurator.from_hash(full.to_config)
    assert_equal "Test pipeline", config.application[:name]
    assert_equal "a.next", config.source[:next_page_selector]
    assert_equal 2, config.source[:max_pages]
    assert_equal "products", config.database[:table]
    assert_equal %w[output/p.json output/p.csv], config.outputs.map { |o| o[:path] }
    assert config.images[:enabled]
    assert_equal "output/p.zip", config.archive[:path]
  end

  def test_pipeline_without_save_or_export
    p = build do
      source "https://example.com"
      extract(items: "li") { field :name, selector: "b" }
    end
    assert_empty p.errors
    config = Configurator.from_hash(p.to_config)
    refute config.database[:enabled]
    assert_empty config.outputs
  end

  def test_lab_example_syntax_works_without_items_selector
    p = DSL.pipeline("Каталог товарів") do
      source "https://example.com/products"
      extract do
        field :name, selector: ".product-title"
        field :price, selector: ".product-price"
        field :category, selector: ".product-category"
      end
      filter :price do |value|
        value.to_s.to_f > 0
      end
      save_to :sqlite, table: "products"
      export :json, path: "output/products.json"
    end
    assert_empty p.errors
    assert_nil p.item_selector
  end

  # --- validation -----------------------------------------------------------------------

  def errors_of(&block) = build(&block).errors

  def test_missing_source
    assert_includes errors_of { extract { field :n, selector: "a" } }.join, "source URL is not defined"
  end

  def test_invalid_source_urls
    ["not a url", "ftp://x.com/a", "http://", "example.com"].each do |url|
      errs = errors_of do
        source url
        extract { field :n, selector: "a" }
      end
      assert_match(/not a valid http\(s\) URL/, errs.join, url)
    end
  end

  def test_no_fields_and_missing_extract
    assert_match(/no fields defined/, errors_of { source "https://e.com" }.join)
    assert_match(/no fields defined/, errors_of { source("https://e.com"); extract {} }.join)
    assert_match(/needs a block/, errors_of { source("https://e.com"); extract }.join)
  end

  def test_bad_field_definitions
    errs = errors_of do
      source "https://e.com"
      extract do
        field :a                                    # no selector
        field :b, selector: "div[["                 # broken CSS
        field :c, selector: "p", normalize: :nope   # unknown normalizer
        field "bad name", selector: "p"
        field :d, selector: "p", scope: :galaxy
        field :e, selector: "p", attr: ""
        field :e, selector: "p"                     # duplicate
      end
    end.join("\n")
    assert_match(/field :a: selector is missing/, errs)
    assert_match(/field :b: selector .* not valid CSS/, errs)
    assert_match(/field :c: unknown normalizer/, errs)
    assert_match(/field :bad name: name must be a valid identifier/, errs)
    assert_match(/field :d: scope must be/, errs)
    assert_match(/field :e: attr must be/, errs)
    assert_match(/field :e is defined 2 times/, errs)
  end

  def test_unsupported_storage_and_export_and_paths
    errs = errors_of do
      source "https://e.com"
      extract { field :n, selector: "a" }
      save_to :mongodb, table: "x y"
      export :xml, path: "o.xml"
      export :json, path: ""
      export :csv, path: "dir/"
      archive_to ""
      download_images to: "", threads: 99
    end.join("\n")
    assert_match(/unsupported storage :mongodb/, errs)
    assert_match(/table "x y" is not a valid identifier/, errs)
    assert_match(/unsupported export format :xml/, errs)
    assert_match(/export json: path must be a non-empty string/, errs)
    assert_match(/export csv: path points to a directory/, errs)
    assert_match(/archive_to:/, errs)
    assert_match(/download_images: directory/, errs)
    assert_match(/threads must be an integer between 1 and 16/, errs)
  end

  def test_filter_problems
    errs = errors_of do
      source "https://e.com"
      extract { field :n, selector: "a" }
      filter :ghost do |v| v end
      filter :n
    end.join("\n")
    assert_match(/undefined field :ghost/, errs)
    assert_match(/filter :n needs a block/, errs)
  end

  def test_option_errors
    errs = errors_of do
      source "https://e.com", timeout: -1, max_pages: 0, delay: -1, next_page: "a[[", color: "red"
      source "https://again.com"
      extract { field :n, selector: "a" }
    end.join("\n")
    %w[timeout max_pages delay next_page unknown\ option source\ is\ defined\ more].each { |part| assert_includes errs, part }
  end

  def test_all_errors_are_reported_at_once
    assert_operator errors_of { export :xml, path: "x" }.size, :>=, 3
  end

  def test_unknown_keywords_raise_syntax_error
    assert_raises(DSL::SyntaxError) { build { sorce "https://e.com" } }
    assert_raises(DSL::SyntaxError) { build { extract { column :x } } }
    assert_raises(DSL::SyntaxError) { DSL.pipeline("x") }
  end

  # --- loading files ---------------------------------------------------------------------

  def test_load_file_returns_pipelines
    with_tmpdir do |dir|
      path = File.join(dir, "p.rb")
      File.write(path, <<~RUBY)
        pipeline "One" do
          source "https://e.com/1"
          extract { field :n, selector: "a" }
        end
        pipeline "Two" do
          source "https://e.com/2"
          extract { field :n, selector: "a" }
        end
      RUBY
      assert_equal ["One", "Two"], DSL.load_file(path).map(&:name)
    end
  end

  def test_load_file_errors
    with_tmpdir do |dir|
      assert_raises(DSL::SyntaxError) { DSL.load_file(File.join(dir, "missing.rb")) }
      File.write(File.join(dir, "a.txt"), "x")
      assert_raises(DSL::SyntaxError) { DSL.load_file(File.join(dir, "a.txt")) }
      File.write(File.join(dir, "empty.rb"), "# nothing")
      assert_match(/does not define any pipeline/, assert_raises(DSL::SyntaxError) { DSL.load_file(File.join(dir, "empty.rb")) }.message)
      File.write(File.join(dir, "bad_syntax.rb"), "pipeline 'x' do\n  source(\nend")
      assert_raises(DSL::SyntaxError) { DSL.load_file(File.join(dir, "bad_syntax.rb")) }
      File.write(File.join(dir, "raises.rb"), "raise 'oops'")
      assert_match(/oops/, assert_raises(DSL::SyntaxError) { DSL.load_file(File.join(dir, "raises.rb")) }.message)
      File.write(File.join(dir, "typo.rb"), "pipeline('x') { sorce 'u' }")
      assert_match(/Unknown DSL keyword 'sorce'/, assert_raises(DSL::SyntaxError) { DSL.load_file(File.join(dir, "typo.rb")) }.message)
    end
  end

  def test_project_example_file_is_valid
    pipelines = DSL.load_file(File.expand_path("../dsl/products_pipeline.rb", __dir__))
    assert_equal 1, pipelines.size
    p = pipelines.first
    assert_empty p.errors
    assert_equal "Історична проза до £35", p.name
    assert_equal 7, p.fields.size
    assert_equal 3, p.filters.size
    assert_equal 2, p.exports.size
    Configurator.from_hash(p.to_config) # must satisfy the shared validation too
  end

  def test_filter_semantics
    p = full
    item = Item.new(name: "Ab", url: "u", price: 0)
    refute p.filters.first.match?(item)
    assert p.filters.first.match?(Item.new(name: "Ab", url: "u", price: 3))
    refute p.filters.first.match?(Item.new(name: "Ab", url: "u")) # nil -> 0.0 -> rejected
    refute p.filters.last.match?(Item.new(name: "A", url: "u"))
  end
end
