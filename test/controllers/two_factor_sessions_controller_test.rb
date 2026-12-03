require "test_helper"

# The half-signed-in step: a correct password, and the code still to come.
class TwoFactorSessionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @member = members(:fiona)
    @totp = Totp.new(@member.otp_secret)
  end

  def give_password(member = @member)
    post session_url, params: { email_address: member.email_address, password: "password123" }
  end

  def current_code(at: Time.current) = @totp.at(at)

  # Six digits that are certainly not any of the three the drift window would
  # accept right now.
  def wrong_code
    valid = (-Totp::DRIFT..Totp::DRIFT).map { |drift| current_code(at: Time.current + drift * Totp::STEP) }
    %w[000000 111111 222222 333333].find { |code| !valid.include?(code) }
  end

  test "a member without a second factor is signed in by the password alone" do
    assert_difference -> { members(:alice).sessions.count }, 1 do
      post session_url, params: { email_address: "alice@example.com", password: "password123" }
    end

    assert_redirected_to root_url
  end

  test "a correct password with 2FA on asks for a code and creates no session" do
    assert_no_difference -> { @member.sessions.count } do
      give_password
    end

    assert_redirected_to two_factor_session_url

    follow_redirect!
    assert_response :success
  end

  test "a code finishes the sign-in" do
    give_password

    assert_difference -> { @member.sessions.count }, 1 do
      post two_factor_session_url, params: { otp_code: current_code }
    end

    assert_redirected_to root_url

    get root_url
    assert_response :success
  end

  test "the code page sends you back where you were going" do
    get invites_url
    assert_redirected_to new_session_url

    give_password
    post two_factor_session_url, params: { otp_code: current_code }

    assert_redirected_to invites_url
  end

  test "a wrong code keeps you on the page and creates no session" do
    give_password

    assert_no_difference -> { @member.sessions.count } do
      post two_factor_session_url, params: { otp_code: "000000" }
    end

    assert_redirected_to two_factor_session_url
    assert_equal "That code didn't work.", flash[:alert]
  end

  test "a code cannot be spent twice" do
    code = current_code

    give_password
    post two_factor_session_url, params: { otp_code: code }
    assert_redirected_to root_url

    delete session_url
    give_password

    assert_no_difference -> { @member.sessions.count } do
      post two_factor_session_url, params: { otp_code: code }
    end
    assert_redirected_to two_factor_session_url
  end

  test "a recovery code works once, and then does not" do
    code = RecoveryCode.replace_all_for!(@member).first

    give_password
    assert_difference -> { @member.sessions.count }, 1 do
      post two_factor_session_url, params: { otp_recovery_code: code }
    end
    assert_redirected_to root_url

    delete session_url
    give_password

    assert_no_difference -> { @member.sessions.count } do
      post two_factor_session_url, params: { otp_recovery_code: code }
    end
    assert_redirected_to two_factor_session_url
  end

  test "a recovery code is accepted in the groups it was shown in" do
    code = RecoveryCode.replace_all_for!(@member).first

    give_password
    post two_factor_session_url, params: { otp_recovery_code: RecoveryCode.readable(code).downcase }

    assert_redirected_to root_url
  end

  test "an empty form is a wrong answer, not a sign-in" do
    give_password

    assert_no_difference -> { @member.sessions.count } do
      post two_factor_session_url, params: { otp_code: "" }
    end

    assert_redirected_to two_factor_session_url
  end

  test "five wrong answers drop the pending token and send you back to the password" do
    give_password

    4.times do
      post two_factor_session_url, params: { otp_code: "000000" }
      assert_redirected_to two_factor_session_url
    end

    post two_factor_session_url, params: { otp_code: "000000" }
    assert_redirected_to new_session_url

    # And the pending token is gone: the code page no longer answers.
    get two_factor_session_url
    assert_redirected_to new_session_url

    assert_no_difference -> { @member.sessions.count } do
      post two_factor_session_url, params: { otp_code: current_code }
    end
    assert_redirected_to new_session_url
  end

  # The first version counted in the Rails session, which is a cookie: keep
  # the one the password step set, send it with every guess, and the count
  # read zero forever. Each wrong answer now spends the token it came with.
  test "a kept copy of the cookie is good for one answer, not five" do
    give_password
    name = cookies.to_hash.keys.find { |key| key.end_with?("_session") }
    kept = cookies[name]

    cookies[name] = kept
    post two_factor_session_url, params: { otp_code: wrong_code }
    assert_redirected_to two_factor_session_url

    cookies[name] = kept
    post two_factor_session_url, params: { otp_code: wrong_code }
    assert_redirected_to new_session_url

    cookies[name] = kept
    assert_no_difference -> { @member.sessions.count } do
      post two_factor_session_url, params: { otp_code: current_code }
    end
    assert_redirected_to new_session_url
  end

  test "giving the password again buys a fresh five" do
    give_password
    5.times { post two_factor_session_url, params: { otp_code: wrong_code } }
    assert_redirected_to new_session_url

    give_password
    assert_difference -> { @member.sessions.count }, 1 do
      post two_factor_session_url, params: { otp_code: current_code }
    end
    assert_redirected_to root_url
  end

  test "the pending token expires after five minutes" do
    give_password

    travel 6.minutes

    get two_factor_session_url
    assert_redirected_to new_session_url

    assert_no_difference -> { @member.sessions.count } do
      post two_factor_session_url, params: { otp_code: current_code }
    end
    assert_redirected_to new_session_url
  end

  test "the code page is no use without a password first" do
    get two_factor_session_url
    assert_redirected_to new_session_url

    post two_factor_session_url, params: { otp_code: current_code }
    assert_redirected_to new_session_url
  end

  # The one that matters most. If any page behind require_authentication opened
  # on the pending token, the second factor would be decoration.
  test "the pending step is not a session: nothing behind authentication opens" do
    give_password

    [ root_url, invites_url, settings_url, notifications_url ].each do |guarded|
      get guarded
      assert_redirected_to new_session_url, "#{guarded} opened on a pending token"
    end
  end

  test "a wrong password never reaches the code page" do
    post session_url, params: { email_address: @member.email_address, password: "wrong" }
    assert_redirected_to new_session_url

    get two_factor_session_url
    assert_redirected_to new_session_url
  end

  # A reset ends with the member signed out, so the next sign-in still asks for
  # the code. Were it otherwise, "forgot password" would be a way around the
  # second factor for anybody holding the mailbox.
  test "a password reset does not route around the second factor" do
    token = @member.generate_token_for(:password_reset)

    put password_url(token), params: { password: "brand new password", password_confirmation: "brand new password" }
    assert_redirected_to new_session_url

    get root_url
    assert_redirected_to new_session_url

    assert_no_difference -> { @member.sessions.count } do
      post session_url, params: { email_address: @member.email_address, password: "brand new password" }
    end
    assert_redirected_to two_factor_session_url
  end

  test "a password reset in flight drops a pending token" do
    give_password

    @member.update!(password: "brand new password", password_confirmation: "brand new password")

    get two_factor_session_url
    assert_redirected_to new_session_url
  end

  # `otp` is already in filter_parameters, which is the whole reason the fields
  # are named otp_code and otp_recovery_code. This asserts the naming is doing
  # that job, because the day somebody calls it `code` the log starts carrying
  # second factors.
  test "a code never reaches the log" do
    code = current_code
    recovery = RecoveryCode.replace_all_for!(@member).first
    log = StringIO.new
    sink = ActiveSupport::Logger.new(log)

    Rails.logger.broadcast_to(sink)
    begin
      give_password
      post two_factor_session_url, params: { otp_code: "000000" }
      post two_factor_session_url, params: { otp_recovery_code: recovery }
      delete session_url
      give_password
      post two_factor_session_url, params: { otp_code: code }
    ensure
      Rails.logger.stop_broadcasting_to(sink)
    end

    assert_includes log.string, "[FILTERED]", "parameters were not logged at all, so this proves nothing"
    assert_not_includes log.string, code
    assert_not_includes log.string, recovery
    assert_not_includes log.string, @member.otp_secret
  end
end
