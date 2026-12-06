# frozen_string_literal: true

require "test_helper"

class ImageDownloaderTest < Minitest::Test
  include TestHelpers

  def setup
    @server = start_site
  end

  def teardown = @server.stop

  def items(urls)
    ItemCollection.new(urls.each_with_index.map { |u, i| Item.new(name: "I#{i}", url: "id#{i}", image_url: u) })
  end

  def downloader(dir, logger: nil, **opts)
    ImageDownloader.new(directory: dir, threads: 3, timeout: 3, respect_robots: false, logger: logger, **opts)
  end

  def test_downloads_in_parallel_and_records_path
    with_tmpdir do |dir|
      col = items(%w[one two free four].map { |n| @server.url("/media/cache/#{n}.png") })
      result = downloader(dir).download_all(col)
      assert_equal [4, 0, 0], [result.downloaded, result.skipped, result.failed]
      assert_equal 4, Dir[File.join(dir, "*.png")].size
      col.each { |i| assert_equal PNG_BYTES, File.binread(i.extra[:image_path]) }
    end
  end

  def test_failures_are_counted_and_do_not_stop_other_downloads
    with_tmpdir do |dir|
      logger, log = capture_logger
      col = items([@server.url("/media/cache/one.png"), @server.url("/nope.png"),
                   "ftp://x/y.png", "http://127.0.0.1:1/z.png", @server.url("/media/cache/two.png")])
      result = downloader(dir, logger: logger).download_all(col)
      assert_equal [2, 0, 3], [result.downloaded, result.skipped, result.failed]
      assert_match(/Image failed/, log.string)
      assert_nil col.to_a[1].extra[:image_path]
    end
  end

  def test_existing_files_are_skipped_on_rerun
    with_tmpdir do |dir|
      col = items([@server.url("/media/cache/one.png")])
      downloader(dir).download_all(col)
      again = downloader(dir).download_all(col)
      assert_equal [0, 1, 0], [again.downloaded, again.skipped, again.failed]
    end
  end

  def test_items_without_image_are_ignored_and_threads_are_clamped
    with_tmpdir do |dir|
      col = ItemCollection.new([Item.new(name: "x", url: "x")])
      result = downloader(dir, threads: 1000).download_all(col)
      assert_equal [0, 0, 0], [result.downloaded, result.skipped, result.failed]
    end
  end
end
