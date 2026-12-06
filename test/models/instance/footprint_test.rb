require "test_helper"

class Instance::FootprintTest < ActiveSupport::TestCase
  setup { @footprint = Instance::Footprint.new }

  test "stored files are every blob, attached or not" do
    before = @footprint.stored_bytes

    ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x" * 1000), filename: "waiting.bin")

    assert_equal before + 1000, @footprint.stored_bytes
  end

  test "each database this environment names has its size on disk" do
    databases = @footprint.databases

    assert_equal ActiveRecord::Base.configurations.configs_for(env_name: Rails.env).map(&:name), databases.map(&:name)
    assert databases.find { it.name == "primary" }.bytes.positive?
  end

  test "a database file that is not there has no size, rather than nothing in it" do
    assert_nil @footprint.send(:bytes_on_disk, "storage/no-such-database.sqlite3")
  end

  test "jobs are counted only where solid_queue runs them" do
    assert_nil @footprint.jobs, "the suite's jobs go through the test adapter"
  end
end
