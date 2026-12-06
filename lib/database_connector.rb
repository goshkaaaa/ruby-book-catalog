# frozen_string_literal: true

require "sqlite3"
require "json"
require "fileutils"
require "logger"

module WebDataCollector
  class DatabaseConnector
    SaveResult = Struct.new(:inserted, :updated, keyword_init: true) do
      def total = inserted + updated
    end

    TABLE_PATTERN = /\A[A-Za-z_][A-Za-z0-9_]*\z/
    COLUMNS = %w[name price category url image_url extra scraped_at].freeze

    attr_reader :path, :table

    def initialize(path:, table:, logger: nil)
      raise DatabaseError, "Invalid table name: #{table.inspect}" unless table.to_s.match?(TABLE_PATTERN)

      @path = path
      @table = table.to_s
      @logger = logger || Logger.new(File::NULL)
      open_database
      create_table
    end

    def save_all(collection)
      ensure_open!
      result = SaveResult.new(inserted: 0, updated: 0)
      @db.transaction do
        collection.each { |item| upsert(item, result) }
      end
      @logger.info("Database #{@path}: #{result.inserted} inserted, #{result.updated} updated")
      result
    rescue SQLite3::Exception => e
      raise DatabaseError, "Cannot save records: #{e.message}"
    end

    def save(item)
      save_all(ItemCollection.new([item]))
    end

    def each_item
      return enum_for(:each_item) unless block_given?

      ensure_open!
      @db.query("SELECT #{COLUMNS.join(', ')} FROM #{@table} ORDER BY id") do |result|
        result.each { |row| yield row_to_item(row) }
      end
    rescue SQLite3::Exception => e
      raise DatabaseError, "Cannot read records: #{e.message}"
    end

    # Materializes everything into an ItemCollection (prefer #each_item for big tables).
    def all
      ItemCollection.new(each_item)
    end

    def find_by_url(url)
      ensure_open!
      row = @db.execute("SELECT #{COLUMNS.join(', ')} FROM #{@table} WHERE url = ?", [url]).first
      row && row_to_item(row)
    rescue SQLite3::Exception => e
      raise DatabaseError, "Cannot read record: #{e.message}"
    end

    def exists?(url)
      ensure_open!
      !@db.get_first_value("SELECT 1 FROM #{@table} WHERE url = ?", [url]).nil?
    rescue SQLite3::Exception => e
      raise DatabaseError, e.message
    end

    def count
      ensure_open!
      @db.get_first_value("SELECT COUNT(*) FROM #{@table}").to_i
    rescue SQLite3::Exception => e
      raise DatabaseError, e.message
    end

    def clear!
      ensure_open!
      @db.execute("DELETE FROM #{@table}")
    rescue SQLite3::Exception => e
      raise DatabaseError, e.message
    end

    def close
      @db.close unless @db.closed?
    end

    private

    def ensure_open!
      raise DatabaseError, "Database #{@path} is closed" if @db.closed?
    end

    def open_database
      FileUtils.mkdir_p(File.dirname(@path)) unless @path == ":memory:"
      @db = SQLite3::Database.new(@path)
      @db.results_as_hash = true
      @db.busy_timeout(3000)
    rescue SQLite3::Exception, SystemCallError => e
      raise DatabaseError, "Cannot open database #{@path.inspect}: #{e.message}"
    end

    def create_table
      @db.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS #{@table} (
          id         INTEGER PRIMARY KEY AUTOINCREMENT,
          name       TEXT NOT NULL,
          price      REAL,
          category   TEXT,
          url        TEXT NOT NULL UNIQUE,
          image_url  TEXT,
          extra      TEXT NOT NULL DEFAULT '{}',
          scraped_at TEXT NOT NULL
        )
      SQL
    rescue SQLite3::Exception => e
      raise DatabaseError, "Cannot create table #{@table}: #{e.message}"
    end

    def upsert(item, result)
      values = [item.name, item.price, item.category, item.image_url,
                JSON.generate(item.extra), item.scraped_at.iso8601]
      if exists?(item.url)
        @db.execute("UPDATE #{@table} SET name = ?, price = ?, category = ?, image_url = ?, " \
                    "extra = ?, scraped_at = ? WHERE url = ?", values + [item.url])
        result.updated += 1
      else
        @db.execute("INSERT INTO #{@table} (name, price, category, image_url, extra, scraped_at, url) " \
                    "VALUES (?, ?, ?, ?, ?, ?, ?)", values + [item.url])
        result.inserted += 1
      end
    end

    def row_to_item(row)
      attrs = COLUMNS.to_h { |col| [col.to_sym, row[col]] }
      attrs[:extra] = JSON.parse(attrs[:extra] || "{}")
      Item.from_h(attrs)
    end
  end
end
