# frozen_string_literal: true

require "test_helper"

class ArchiverTest < Minitest::Test
  include TestHelpers

  def test_zips_files_and_directories_recursively
    with_tmpdir do |dir|
      File.write(File.join(dir, "a.json"), "{}")
      FileUtils.mkdir_p(File.join(dir, "images", "sub"))
      File.binwrite(File.join(dir, "images", "1.png"), PNG_BYTES)
      File.write(File.join(dir, "images", "sub", "2.txt"), "two")
      zip = File.join(dir, "out", "pack.zip")

      Archiver.create(zip, paths: [File.join(dir, "a.json"), File.join(dir, "images"), File.join(dir, "missing")])

      names = Zip::File.open(zip) { |z| z.map(&:name) }.sort
      assert_equal ["a.json", "images/1.png", "images/sub/2.txt"], names
      assert_equal PNG_BYTES, Zip::File.open(zip) { |z| z.read("images/1.png").b }
    end
  end

  def test_archive_does_not_contain_itself
    with_tmpdir do |dir|
      File.write(File.join(dir, "a.txt"), "x")
      zip = File.join(dir, "a.zip")
      Archiver.create(zip, paths: [dir])
      Archiver.create(zip, paths: [dir]) # second run, archive already inside the directory
      assert_equal ["#{File.basename(dir)}/a.txt"], Zip::File.open(zip) { |z| z.map(&:name) }
    end
  end

  def test_nothing_to_archive_raises
    with_tmpdir { |dir| assert_raises(ExportError) { Archiver.create(File.join(dir, "x.zip"), paths: [File.join(dir, "no")]) } }
  end
end
