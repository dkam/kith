require "test_helper"

class LocationKeyTest < ActiveSupport::TestCase
  test "a new key is shown once and stored only as its digest" do
    key = LocationKey.create!(member: members(:carol), name: "Carol's phone")

    assert_equal LocationKey::TOKEN_LENGTH, key.token.length
    assert_equal Digest::SHA256.hexdigest(key.token), key.token_digest
    assert_nil LocationKey.find(key.id).token, "a key read back from the database has no key in it"
  end

  test "authenticate finds the key, and so the member, behind a key" do
    assert_equal members(:alice), LocationKey.authenticate("alices_phone-key").member
  end

  test "authenticate refuses a blank or unknown key" do
    assert_nil LocationKey.authenticate(nil)
    assert_nil LocationKey.authenticate("")
    assert_nil LocationKey.authenticate("nosuchkeyatall0000000000")
  end

  test "a key unused for 180 days has expired, and is deleted when it is next presented" do
    key = location_keys(:alices_phone)
    key.update_columns(created_at: 200.days.ago, last_used_at: 181.days.ago)

    assert_nil LocationKey.authenticate("alices_phone-key")
    assert_not LocationKey.exists?(key.id)
  end

  test "using a key keeps it alive" do
    key = location_keys(:alices_phone)
    key.update_columns(created_at: 200.days.ago, last_used_at: 179.days.ago)

    assert_equal key, LocationKey.authenticate("alices_phone-key")
  end

  test "a key that has never been used ages from when it was made" do
    location_keys(:alices_phone).update_columns(created_at: 181.days.ago, last_used_at: nil)

    assert_nil LocationKey.authenticate("alices_phone-key")
  end

  test "a key has a name" do
    assert_not LocationKey.new(member: members(:carol), name: "").valid?
    assert_not LocationKey.new(member: members(:carol), name: "x" * (LocationKey::NAME_LIMIT + 1)).valid?
  end

  test "a member's keys go with them" do
    assert_equal :delete_all, Member.reflect_on_association(:location_keys).options[:dependent]
  end
end
