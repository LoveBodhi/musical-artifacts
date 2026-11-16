require "test_helper"
require './lib/file_extractors/file_extractor'
require 'zip'
require 'tmpdir'
require 'fileutils'
require 'securerandom'

class ZipExtractorTest < ActiveSupport::TestCase

  test "does not extract entries with paths outside the extraction directory" do
    entry_name = "zip_extractor_traversal_#{SecureRandom.hex(8)}.zip"
    outside_path = File.join(Dir.tmpdir, entry_name)

    begin
      with_zip("../tmp/#{entry_name}", "payload") do |path|
        FileExtractor::ZipExtractor.new(path).file_list
      end

      refute File.exist?(outside_path), "zip entry was extracted outside the extraction directory"
    ensure
      FileUtils.rm_f(outside_path)
    end
  end

  test "does not overwrite or delete files in the shared tmp directory" do
    entry_name = "zip_extractor_shared_tmp_#{SecureRandom.hex(8)}.zip"
    outside_path = File.join(Dir.tmpdir, entry_name)
    File.write(outside_path, "original")

    begin
      with_zip(entry_name, "payload") do |path|
        FileExtractor::ZipExtractor.new(path).file_list
      end

      assert File.exist?(outside_path), "zip extraction deleted a file from the shared tmp directory"
      assert_equal "original", File.read(outside_path)
    ensure
      FileUtils.rm_f(outside_path)
    end
  end

  test "does not process symlink entries" do
    entry_name = "zip_extractor_symlink_#{SecureRandom.hex(8)}.zip"
    outside_path = File.join(Dir.tmpdir, entry_name)

    begin
      with_zip_with_nested_file(outside_path, 'nested.txt', 'nested contents')

      file_list = with_symlink_zip(entry_name, outside_path) do |path|
        FileExtractor::ZipExtractor.new(path).file_list
      end

      assert_includes file_list, entry_name
      refute_includes file_list, "#{entry_name}/nested.txt"
      assert File.exist?(outside_path), "symlink entry was resolved and its target was deleted"
    ensure
      FileUtils.rm_f(outside_path)
    end
  end

  private

  def with_zip(entry_name, contents)
    Dir.mktmpdir('zip-extractor-test') do |directory|
      path = File.join(directory, 'archive.zip')
      Zip::OutputStream.open(path) do |zip|
        zip.put_next_entry(entry_name)
        zip.write(contents)
      end

      yield path
    end
  end

  def with_symlink_zip(entry_name, contents)
    Dir.mktmpdir('zip-extractor-test') do |directory|
      path = File.join(directory, 'archive.zip')
      Zip::OutputStream.open(path) do |zip|
        entry = Zip::Entry.new(path, entry_name)
        entry.instance_variable_set(:@ftype, :symlink)
        zip.put_next_entry(entry)
        zip.write(contents)
      end

      yield path
    end
  end

  def with_zip_with_nested_file(path, entry_name, contents)
    Zip::OutputStream.open(path) do |zip|
      zip.put_next_entry(entry_name)
      zip.write(contents)
    end
  end

end
