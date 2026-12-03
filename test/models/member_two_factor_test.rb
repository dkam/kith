require "test_helper"

class MemberTwoFactorTest < ActiveSupport::TestCase
  setup do
    @member = members(:fiona)
    @totp = Totp.new(@member.otp_secret)
  end

  test "two_factor? is the timestamp and nothing else" do
    assert_predicate @member, :two_factor?
    assert_not_predicate members(:alice), :two_factor?
  end

  # The fixture is the proof that encrypt_fixtures is on: a secret stored as
  # plaintext would not come back as the RFC seed, and every code below would
  # be wrong for a reason nobody would look for here.
  test "the secret is stored encrypted and read back intact" do
    assert_equal "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ", @member.otp_secret
    assert_not_equal @member.otp_secret,
      Member.connection.select_value("SELECT otp_secret FROM members WHERE id = #{@member.id}")
  end

  test "a current code is accepted and moves the replay clock forward" do
    assert @member.verify_otp(@totp.at(Time.current))
    assert_equal @totp.step_at(Time.current), @member.reload.otp_last_step
  end

  test "the same code is refused the second time" do
    code = @totp.at(Time.current)

    assert @member.verify_otp(code)
    assert_not @member.verify_otp(code), "a code must not be spendable twice"
  end

  # Two requests carrying the same code at once: each loaded the member before
  # either had spent it, so each holds the old step. Only one may win.
  test "the same code is refused to a second copy that loaded before the first spent it" do
    code = @totp.at(Time.current)
    first = Member.find(@member.id)
    second = Member.find(@member.id)

    assert first.verify_otp(code)
    assert_not second.verify_otp(code), "two simultaneous requests both spent one code"
    assert_equal @totp.step_at(Time.current), first.otp_last_step
    assert_not first.changed?
  end

  test "a wrong code is refused and moves nothing" do
    @member.update!(otp_last_step: 1)

    assert_not @member.verify_otp("000000")
    assert_equal 1, @member.reload.otp_last_step
  end

  test "a member with no secret refuses every code" do
    assert_not members(:alice).verify_otp("000000")
    assert_not members(:alice).verify_otp(Totp.new(Totp.random_secret).at(Time.current))
  end

  test "turning it on stores the secret, stamps it, and holds the confirming step" do
    alice = members(:alice)
    secret = Totp.random_secret
    step = Totp.new(secret).step_at(Time.current)

    codes = alice.enable_two_factor!(secret: secret, step: step)

    assert_predicate alice.reload, :two_factor?
    assert_equal secret, alice.otp_secret
    assert_equal step, alice.otp_last_step
    assert_equal RecoveryCode::COUNT, codes.length

    assert_not alice.verify_otp(Totp.new(secret).at(Time.current)),
      "the code that confirmed setup must not also open a session"
  end

  test "turning it on ends every other session, and keeps the one asking" do
    alice = members(:alice)
    kept = alice.sessions.create!
    2.times { alice.sessions.create! }

    alice.enable_two_factor!(secret: Totp.random_secret, step: 1, keeping: kept)

    assert_equal [ kept.id ], alice.sessions.reload.pluck(:id)
  end

  test "turning it on with nothing to keep ends them all" do
    alice = members(:alice)
    2.times { alice.sessions.create! }

    alice.enable_two_factor!(secret: Totp.random_secret, step: 1)

    assert_empty alice.sessions.reload
  end

  test "turning it off clears the secret and the codes" do
    RecoveryCode.replace_all_for!(@member)

    @member.disable_two_factor!

    assert_not_predicate @member.reload, :two_factor?
    assert_nil @member.otp_secret
    assert_nil @member.otp_last_step
    assert_empty @member.recovery_codes.reload
  end

  # The console's way out, beside Member.reset_password!. Reading the server's
  # console is already the highest credential this instance has.
  test "the console turns it off and signs the member out everywhere" do
    @member.sessions.create!
    RecoveryCode.replace_all_for!(@member)

    assert_equal @member, Member.disable_two_factor!("fiona@example.com")

    assert_not_predicate @member.reload, :two_factor?
    assert_empty @member.sessions.reload
    assert_empty @member.recovery_codes.reload
  end

  test "the console takes a handle as well as an email address" do
    assert_equal @member, Member.disable_two_factor!("@fiona")
    assert_not_predicate @member.reload, :two_factor?
  end

  test "the console says so when nobody answers to that name" do
    assert_raises ActiveRecord::RecordNotFound do
      Member.disable_two_factor!("nobody@example.com")
    end
  end

  # The pending token is the whole of the half-signed-in state. It is not a
  # session and it does not live in the database: five minutes in a signed
  # cookie, and nothing else.
  test "a pending token finds its member back" do
    token = @member.generate_token_for(:two_factor)

    assert_equal @member, Member.find_by_token_for(:two_factor, token)
  end

  test "a pending token expires after five minutes" do
    token = @member.generate_token_for(:two_factor)

    travel 4.minutes
    assert_equal @member, Member.find_by_token_for(:two_factor, token)

    travel 2.minutes
    assert_nil Member.find_by_token_for(:two_factor, token)
  end

  # Keyed on the password salt, the way Rails keys its own password-reset
  # token. A reset in flight therefore cannot be used to walk past the code
  # page: changing the password drops the pending token with it.
  test "changing the password kills a pending token" do
    token = @member.generate_token_for(:two_factor)

    @member.update!(password: "a whole new password", password_confirmation: "a whole new password")

    assert_nil Member.find_by_token_for(:two_factor, token)
  end

  test "one member's pending token is no good for another" do
    token = @member.generate_token_for(:two_factor)

    assert_not_equal members(:alice), Member.find_by_token_for(:two_factor, token)
  end

  # The count lives in the database rather than the cookie, and the token is
  # keyed on it, so a wrong answer spends the token it came with.
  test "a wrong answer is counted, and spends every pending token issued before it" do
    token = @member.generate_token_for(:two_factor)

    assert_equal 1, @member.missed_second_factor!
    assert_equal 1, @member.reload.otp_failed_attempts
    assert_nil Member.find_by_token_for(:two_factor, token)

    following = @member.generate_token_for(:two_factor)
    assert_equal @member, Member.find_by_token_for(:two_factor, following)
  end

  # Not a stale copy's idea of the count: two guesses that both loaded the
  # member at zero still come to two.
  test "a wrong answer is counted against the database, not the copy in hand" do
    stale = Member.find(@member.id)

    @member.missed_second_factor!

    assert_equal 2, stale.missed_second_factor!
  end
end
