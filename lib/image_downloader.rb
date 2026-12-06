# frozen_string_literal: true

require "digest"
require "fileutils"
require "logger"
require "uri"
require "mechanize"

module WebDataCollector
  class ImageDownloader
    Result = Struct.new(:downloaded, :skipped, :failed, keyword_init: true)

    MAX_THREADS = 16

    def initialize(directory:, threads: 4, timeout: 15, user_agent: MechanizeFetcher::DEFAULT_USER_AGENT,
                   respect_robots: true, logger: nil)
      @directory = directory
      @threads = threads.to_i.clamp(1, MAX_THREADS)
      @timeout = timeout
      @user_agent = user_agent
      @respect_robots = respect_robots
      @logger = logger || Logger.new(File::NULL)
    end

    def download_all(collection)
      FileUtils.mkdir_p(@directory)
      queue = Queue.new
      collection.each { |item| queue << item if item.image_url }
      result = Result.new(downloaded: 0, skipped: 0, failed: 0)
      mutex = Mutex.new

      workers = Array.new([@threads, queue.size].min) do
        Thread.new do
          agent = build_agent
          loop do
            item = begin
              queue.pop(true)
            rescue ThreadError
              break
            end
            outcome = download_one(agent, item, mutex)
            mutex.synchronize { result[outcome] += 1 }
          end
        end
      end
      workers.each(&:join)
      @logger.info("Images: #{result.downloaded} downloaded, #{result.skipped} already present, #{result.failed} failed")
      result
    end

    private

    def build_agent
      Mechanize.new do |a|
        a.open_timeout = @timeout
        a.read_timeout = @timeout
        a.user_agent = @user_agent
        a.robots = @respect_robots
        a.max_history = 1
      end
    end

    def download_one(agent, item, mutex)
      uri = URI.parse(item.image_url)
      unless %w[http https].include?(uri.scheme)
        @logger.warn("Image skipped (unsupported URL): #{item.image_url}")
        return :failed
      end

      path = File.join(@directory, local_name(item.image_url, uri))
      outcome = :skipped
      unless File.exist?(path)
        File.binwrite(path, agent.get(item.image_url).body)
        outcome = :downloaded
      end
      mutex.synchronize { item.extra[:image_path] = path }
      outcome
    rescue *NETWORK_ERRORS => e
      @logger.warn("Image failed #{item.image_url}: #{e.class}: #{e.message}")
      :failed
    end

    def local_name(url, uri)
      ext = File.extname(uri.path.to_s)
      ext = ".img" unless ext.match?(/\A\.[A-Za-z0-9]{1,5}\z/)
      "#{Digest::SHA1.hexdigest(url)[0, 16]}#{ext.downcase}"
    end
  end
end
