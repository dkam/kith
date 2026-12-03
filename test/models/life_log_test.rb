require "test_helper"

class LifeLogTest < ActiveSupport::TestCase
  # --- open_to? ---------------------------------------------------------------

  test "open to a member with two-factor sign-in" do
    assert members(:fiona).two_factor?
    assert LifeLog.open_to?(members(:fiona))
  end

  test "closed to a member with a password and nothing else" do
    assert_not members(:alice).two_factor?
    assert_not LifeLog.open_to?(members(:alice))
  end

  test "closed the moment two-factor sign-in is turned off" do
    members(:fiona).disable_two_factor!

    assert_not LifeLog.open_to?(members(:fiona))
  end

  test "never open to nobody" do
    assert_not LifeLog.open_to?(nil)
  end

  # Fiona holds a second factor, so the only thing missing is the key.
  test "closed when the points could not be encrypted" do
    config = ActiveRecord::Encryption.config
    was = config.primary_key
    config.primary_key = nil

    assert_not LifeLog.open_to?(members(:fiona))
  ensure
    config.primary_key = was
  end
end
