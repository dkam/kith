require "test_helper"

class LifeLogTest < ActiveSupport::TestCase
  # --- open_to? ---------------------------------------------------------------

  test "open to a member here, where two-factor sign-in is stood in for" do
    assert LifeLog.open_to?(members(:alice))
  end

  test "never open to nobody" do
    assert_not LifeLog.open_to?(nil)
  end

  test "closed without two-factor sign-in, which is how production runs" do
    without_two_factor_bypass do
      assert_not LifeLog.open_to?(members(:alice))
    end
  end

  test "closed when the points could not be encrypted" do
    config = ActiveRecord::Encryption.config
    was = config.primary_key
    config.primary_key = nil

    assert_not LifeLog.open_to?(members(:alice))
  ensure
    config.primary_key = was
  end
end
