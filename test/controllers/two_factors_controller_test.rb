require "test_helper"

# Turning it on, turning it off, and making new recovery codes.
class TwoFactorsControllerTest < ActionDispatch::IntegrationTest
  test "the setup page is never cached, because the QR code is the secret" do
    sign_in_as members(:alice)

    get settings_two_factor_url

    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "the setup page offers the secret three ways" do
    sign_in_as members(:alice)

    get settings_two_factor_url
    secret = session[:pending_otp_secret]

    assert_not_nil secret
    assert_match(/\A[A-Z2-7]{32}\z/, secret)

    assert_includes response.body, "<svg", "no QR code"
    assert_includes response.body, secret, "the secret is not typeable"
    assert_includes response.body, "otpauth://totp/Kith:alice", "no URI to paste"
  end

  # Otherwise every reload hands out a secret the app has not been shown, and
  # the code the member is looking at stops confirming anything.
  test "reloading the setup page keeps the same unconfirmed secret" do
    sign_in_as members(:alice)

    get settings_two_factor_url
    first = session[:pending_otp_secret]

    get settings_two_factor_url
    assert_equal first, session[:pending_otp_secret]
  end

  # A secret begun and abandoned must not be waiting for the next person on
  # this browser: if the first one scanned it, they would hold the second
  # one's factor.
  test "signing out takes an unconfirmed secret with it" do
    sign_in_as members(:alice)
    get settings_two_factor_url
    abandoned = session[:pending_otp_secret]

    delete session_url
    assert_nil session[:pending_otp_secret]

    sign_in_as members(:bob)
    get settings_two_factor_url
    assert_not_equal abandoned, session[:pending_otp_secret]
  end

  # A session can end without a sign-out here — a password reset, or 2FA
  # turned on from another device — so the secret is tied to its member too.
  test "a secret minted for one member is never shown to, or confirmed by, another" do
    sign_in_as members(:alice)
    get settings_two_factor_url
    abandoned = session[:pending_otp_secret]
    members(:alice).sessions.destroy_all

    sign_in_as members(:bob)
    post settings_two_factor_url, params: { otp_code: Totp.new(abandoned).at(Time.current) }
    assert_response :unprocessable_content
    assert_not members(:bob).reload.two_factor?

    get settings_two_factor_url
    assert_not_equal abandoned, session[:pending_otp_secret]
    assert_not_includes response.body, abandoned
  end

  test "a code confirms it, and the recovery codes are shown once" do
    alice = members(:alice)
    sign_in_as alice

    get settings_two_factor_url
    secret = session[:pending_otp_secret]

    post settings_two_factor_url, params: { otp_code: Totp.new(secret).at(Time.current) }

    assert_response :success
    assert_predicate alice.reload, :two_factor?
    assert_equal secret, alice.otp_secret
    assert_equal RecoveryCode::COUNT, alice.recovery_codes.unused.count
    assert_nil session[:pending_otp_secret], "the pending secret outlived its confirmation"
    assert_equal "no-store", response.headers["Cache-Control"]

    # The codes themselves, in the body, exactly once — they are never stored
    # in plaintext and never shown again.
    shown = response.body.scan(/[A-Z2-7]{4} [A-Z2-7]{4} [A-Z2-7]{4} [A-Z2-7]{4}/)
    assert_equal RecoveryCode::COUNT, shown.length
  end

  test "a wrong code confirms nothing" do
    alice = members(:alice)
    sign_in_as alice

    get settings_two_factor_url
    post settings_two_factor_url, params: { otp_code: "000000" }

    assert_response :unprocessable_content
    assert_not_predicate alice.reload, :two_factor?
    assert_empty alice.recovery_codes
    assert_not_nil session[:pending_otp_secret], "the member has to start the setup over"
  end

  test "confirming with no secret in flight does nothing" do
    alice = members(:alice)
    sign_in_as alice

    post settings_two_factor_url, params: { otp_code: "000000" }

    assert_not_predicate alice.reload, :two_factor?
  end

  test "turning it on ends every other session and keeps this one" do
    alice = members(:alice)
    sign_in_as alice
    2.times { alice.sessions.create! }

    get settings_two_factor_url
    secret = session[:pending_otp_secret]
    post settings_two_factor_url, params: { otp_code: Totp.new(secret).at(Time.current) }

    assert_equal 1, alice.sessions.reload.count

    # And this one still works.
    get settings_url
    assert_response :success
  end

  test "a member who already has it on is shown how to turn it off" do
    sign_in_as members(:fiona)

    get settings_two_factor_url

    assert_response :success
    assert_nil session[:pending_otp_secret], "a new secret was made for a member who has one"
    assert_select "form[action=?][method=post]", settings_two_factor_path
  end

  test "turning it off needs the password and a current code" do
    member = members(:fiona)
    code = Totp.new(member.otp_secret).at(Time.current)
    sign_in_as member

    delete settings_two_factor_url, params: { password: "wrong", otp_code: code }
    assert_predicate member.reload, :two_factor?

    delete settings_two_factor_url, params: { password: "password123", otp_code: "000000" }
    assert_predicate member.reload, :two_factor?

    delete settings_two_factor_url, params: { password: "password123", otp_code: code }
    assert_redirected_to settings_url
    assert_not_predicate member.reload, :two_factor?
    assert_nil member.otp_secret
  end

  test "turning it off takes the recovery codes with it" do
    member = members(:fiona)
    RecoveryCode.replace_all_for!(member)
    code = Totp.new(member.otp_secret).at(Time.current)
    sign_in_as member

    delete settings_two_factor_url, params: { password: "password123", otp_code: code }

    assert_empty member.recovery_codes.reload
  end

  test "new recovery codes need a current code, and replace the old ones" do
    member = members(:fiona)
    old = RecoveryCode.replace_all_for!(member)
    sign_in_as member

    post settings_two_factor_recovery_codes_url, params: { otp_code: "000000" }
    assert_redirected_to settings_two_factor_url
    assert RecoveryCode.claim!(member, old.first), "the old codes were replaced on a wrong code"

    code = Totp.new(member.otp_secret).at(Time.current)
    post settings_two_factor_recovery_codes_url, params: { otp_code: code }

    assert_response :success
    assert_equal RecoveryCode::COUNT, member.recovery_codes.reload.unused.count
    assert_not RecoveryCode.claim!(member, old.second), "an old code survived"
  end

  test "a member without 2FA cannot ask for recovery codes" do
    sign_in_as members(:alice)

    post settings_two_factor_recovery_codes_url, params: { otp_code: "000000" }

    assert_empty members(:alice).recovery_codes.reload
  end

  test "none of it answers to a stranger" do
    get settings_two_factor_url
    assert_redirected_to new_session_url

    post settings_two_factor_url, params: { otp_code: "000000" }
    assert_redirected_to new_session_url

    delete settings_two_factor_url, params: { password: "password123", otp_code: "000000" }
    assert_redirected_to new_session_url

    post settings_two_factor_recovery_codes_url, params: { otp_code: "000000" }
    assert_redirected_to new_session_url
  end

  test "the settings page says which it is" do
    sign_in_as members(:alice)
    get settings_url
    assert_select "a[href=?]", settings_two_factor_path

    sign_in_as members(:fiona)
    get settings_url
    assert_select "a[href=?]", settings_two_factor_path
  end

  # Reachable in the wild, not hypothetical: AR_ENCRYPTION_* were documented as
  # optional right up until this feature, because the one encrypted column was
  # never written. members.otp_secret *is* written, so an instance that never
  # set them would 500 the moment a member pressed the button. One sentence
  # naming the fix is worth more than a stack trace naming nothing.
  test "an instance with no encryption keys says so instead of raising" do
    sign_in_as members(:alice)

    without_encryption_keys do
      get settings_two_factor_url
      assert_redirected_to settings_url
      assert_match(/AR_ENCRYPTION_PRIMARY_KEY/, flash[:alert])

      post settings_two_factor_url, params: { otp_code: "000000" }
      assert_redirected_to settings_url
    end

    assert_not_predicate members(:alice).reload, :two_factor?
  end

  # The secret must not be written down on the way past, either.
  test "a secret never reaches the log" do
    sign_in_as members(:alice)
    log = StringIO.new
    sink = ActiveSupport::Logger.new(log)

    Rails.logger.broadcast_to(sink)
    begin
      get settings_two_factor_url
      secret = session[:pending_otp_secret]
      post settings_two_factor_url, params: { otp_code: Totp.new(secret).at(Time.current) }
    ensure
      Rails.logger.stop_broadcasting_to(sink)
    end

    assert_not_includes log.string, secret
  end

  private
    def without_encryption_keys
      config = ActiveRecord::Encryption.config
      was = config.primary_key
      config.primary_key = nil

      yield
    ensure
      config.primary_key = was
    end
end
