# frozen_string_literal: true

module WebDataCollector
  class Engine
    Summary = Struct.new(:status, :source_url, :fetched, :filtered_out, :processed, :inserted, :updated,
                         :exported, :images_downloaded, :archive_path, :errors, :duration, keyword_init: true) do
      def success? = status != :failed

      def to_s
        state = { ok: "завершено", partial: "завершено з попередженнями", failed: "перервано" }
        lines = ["Стан: #{state.fetch(status)}",
                 "Джерело: #{source_url}",
                 "Знайдено: #{fetched}",
                 "Відсіяно: #{filtered_out}",
                 "Після відбору: #{processed}",
                 "Нових записів у БД: #{inserted}, оновлено: #{updated}"]
        lines << "Файли: #{exported.join(', ')}" unless exported.empty?
        lines << "Зображення: #{images_downloaded}" if images_downloaded.positive?
        lines << "Архів: #{archive_path}" if archive_path
        lines << "Тривалість: #{format('%.2f', duration)} с"
        errors.each { |e| lines << "Подробиці: #{e}" }
        lines.join("\n")
      end
    end

    def initialize(config, filters: [], logger: nil, fetcher: nil)
      @config = config
      @filters = filters
      @fetcher = fetcher
      @logger = logger || AppLogger.build(file: config.application[:log_file], level: config.application[:log_level])
    end

    def run
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      summary = Summary.new(status: :ok, source_url: @config.source[:url], fetched: 0, filtered_out: 0,
                            processed: 0, inserted: 0, updated: 0, exported: [], images_downloaded: 0,
                            archive_path: nil, errors: [], duration: 0.0)
      @logger.info("=== #{@config.application[:name]} started ===")
      @logger.info("Source: #{summary.source_url}")
      execute(summary)
      summary.duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      @logger.info("=== finished: status=#{summary.status} fetched=#{summary.fetched} " \
                   "saved=#{summary.inserted + summary.updated} in #{format('%.2f', summary.duration)}s ===")
      summary
    end

    private

    def execute(summary)
      collection = collect(summary)
      @logger.info("Fetched #{summary.fetched} record(s)")
      if summary.fetched.zero?
        problem(summary, "No records were extracted from the source - check the selectors and the page structure")
        return
      end
      @logger.info("Filters kept #{summary.processed} of #{summary.fetched} record(s)") unless @filters.empty?
      return @logger.info("No records left after filtering") if collection.empty?

      soft(summary, "images") { download_images(collection, summary) } if @config.images[:enabled]
      save(collection, summary) if @config.database[:enabled]
      soft(summary, "export") { export(collection, summary) }
      soft(summary, "archive") { archive(summary) } if @config.archive[:enabled]
    rescue Error => e
      fail!(summary, e)
    rescue StandardError => e
      @logger.error("Unexpected #{e.class}: #{e.message}\n#{e.backtrace&.first(8)&.join("\n")}")
      fail!(summary, StandardError.new("Unexpected error: #{e.message}"))
    end

    def collect(summary)
      parser = SimpleWebsiteParser.from_config(@config.source, logger: @logger, fetcher: @fetcher)
      fetched = 0
      stream = parser.items.map do |item|
        fetched += 1
        item
      end
      stream = stream.select { |item| @filters.all? { |f| f.match?(item, @logger) } } unless @filters.empty?
      collection = ItemCollection.new(stream)
      summary.fetched = fetched
      summary.processed = collection.size
      summary.filtered_out = fetched - collection.size
      parser.errors.each { |msg| problem(summary, msg) }
      collection
    end

    def download_images(collection, summary)
      cfg = @config.images
      result = ImageDownloader.new(directory: cfg[:directory], threads: cfg[:threads],
                                   timeout: @config.source[:timeout], user_agent: @config.source[:user_agent],
                                   respect_robots: @config.source[:respect_robots], logger: @logger)
                              .download_all(collection)
      summary.images_downloaded = result.downloaded
      problem(summary, "#{result.failed} image(s) could not be downloaded") if result.failed.positive?
    end

    def save(collection, summary)
      db = DatabaseConnector.new(path: @config.database[:path], table: @config.database[:table], logger: @logger)
      begin
        result = db.save_all(collection)
        summary.inserted = result.inserted
        summary.updated = result.updated
      ensure
        db.close
      end
    end

    def export(collection, summary)
      @config.outputs.each do |out|
        summary.exported << Exporters.for(out[:format]).export(collection, out[:path])
        @logger.info("Exported #{collection.size} record(s) to #{out[:path]}")
      end
    end

    def archive(summary)
      paths = summary.exported.dup
      paths << @config.images[:directory] if @config.images[:enabled]
      summary.archive_path = Archiver.create(@config.archive[:path], paths: paths, logger: @logger)
    end

    def soft(summary, stage)
      yield
    rescue Error => e
      @logger.error("#{stage} failed: #{e.message}")
      problem(summary, "#{stage}: #{e.message}")
    rescue StandardError => e
      @logger.error("#{stage} failed unexpectedly: #{e.class}: #{e.message}")
      problem(summary, "#{stage}: unexpected error #{e.message}")
    end

    def problem(summary, message)
      summary.errors << message
      summary.status = :partial if summary.status == :ok
    end

    def fail!(summary, error)
      @logger.error("Critical error (#{error.class}): #{error.message}")
      summary.errors << error.message
      summary.status = :failed
    end
  end
end
