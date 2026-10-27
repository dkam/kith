require "test_helper"

class RecoveryCodeTest < ActiveSupport::TestCase
  setup { @member = members(:fiona) }

  test "making codes gives ten of them, in plaintext, exactly once" do
    codes = RecoveryCode.replace_all_for!(@member)

    assert_equal RecoveryCode::COUNT, codes.length
    assert_equal codes.length, codes.uniq.length
    assert_equal RecoveryCode::COUNT, @member.recovery_codes.unused.count

    codes.each do |code|
      assert_match(/\A[A-Z2-7]{#{RecoveryCode::LENGTH}}\z/, code)
    end
  end

  # Eighty bits each. The digest is what the database holds, so a copy of the
  # table is not a copy of the codes.
  test "the plaintext is never stored" do
    codes = RecoveryCode.replace_all_for!(@member)

    @member.recovery_codes.reload.each do |stored|
      assert_not_includes codes, stored.digest
      assert_equal 64, stored.digest.length, "a SHA-256 digest in hex"
    end
  end

  test "making new codes replaces every old one" do
    old = RecoveryCode.replace_all_for!(@member)
    new = RecoveryCode.replace_all_for!(@member)

    assert_equal RecoveryCode::COUNT, @member.recovery_codes.reload.count

    old.each { |code| assert_not RecoveryCode.claim!(@member, code), "an old code still worked" }
    new.each { |code| assert RecoveryCode.claim!(@member, code), "a new code did not work" }
  end

  test "a code works once and then never again" do
    code = RecoveryCode.replace_all_for!(@member).first

    assert RecoveryCode.claim!(@member, code)
    assert_not RecoveryCode.claim!(@member, code), "a recovery code is single use"
  end

  # Spent rather than deleted, so the member can be told how many are left.
  test "a spent code is kept, and stops counting as unused" do
    code = RecoveryCode.replace_all_for!(@member).first
    RecoveryCode.claim!(@member, code)

    assert_equal RecoveryCode::COUNT, @member.recovery_codes.reload.count
    assert_equal RecoveryCode::COUNT - 1, @member.recovery_codes.unused.count
    assert_not_nil @member.recovery_codes.where.not(used_at: nil).sole.used_at
  end

  test "one member's codes are no good to another" do
    code = RecoveryCode.replace_all_for!(@member).first

    assert_not RecoveryCode.claim!(members(:alice), code)
    assert RecoveryCode.claim!(@member, code), "and the real owner can still spend it"
  end

  test "a code is read past the spaces and the case it is shown in" do
    code = RecoveryCode.replace_all_for!(@member).first

    assert RecoveryCode.claim!(@member, RecoveryCode.readable(code).downcase)
  end

  test "nonsense is refused rather than raising" do
    RecoveryCode.replace_all_for!(@member)

    [ nil, "", "   ", "not-a-code", "A" * RecoveryCode::LENGTH ].each do |rubbish|
      assert_not RecoveryCode.claim!(@member, rubbish), "#{rubbish.inspect} should not pass"
    end
  end

  test "codes are shown in groups of four, which is how they get typed back" do
    assert_equal "ABCD EFGH IJKL MNOP", RecoveryCode.readable("ABCDEFGHIJKLMNOP")
  end

  test "losing the member takes the codes with it" do
    RecoveryCode.replace_all_for!(@member)

    assert_difference -> { RecoveryCode.count }, -RecoveryCode::COUNT do
      @member.destroy!
    end
  end
end
