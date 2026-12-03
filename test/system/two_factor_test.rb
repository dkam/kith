require "application_system_test_case"

# The whole of it once, through a browser: turn two-step sign-in on, sign out,
# come back with a code from the app, and come back again with a recovery code.
#
# This is one of the two places that drives the real sign-in form — the other
# is HappyPathTest — because a second factor that works in integration tests
# and not in a browser is a second factor nobody can use.
class TwoFactorTest < ApplicationSystemTestCase
  setup { @member = members(:alice) }

  test "turning it on, then signing in with a code and with a recovery code" do
    sign_in_as @member

    # --- Turn it on -------------------------------------------------------
    visit settings_path
    click_on "Set up two-step sign-in"

    # Asserted on the prose, not on the step labels: `.label` is uppercased by
    # CSS, and assert_text reads what is rendered.
    assert_text "Somebody who learns your password still can't get in."
    assert_selector "svg[role='img']"   # the QR code

    secret = secret_on_the_page
    assert_match(/\A[A-Z2-7]{32}\z/, secret)

    type_into "2. Type the code it shows", Totp.new(secret).at(Time.current)
    click_on "Turn on two-step sign-in"

    # --- The codes, once --------------------------------------------------
    assert_text "This is the only time these are shown"
    codes = recovery_codes_on_the_page
    assert_equal RecoveryCode::COUNT, codes.length

    assert_predicate @member.reload, :two_factor?

    click_on "I've saved them"
    assert_text "Two-step sign-in is on"

    sign_out_from_settings

    # --- Back in with a recovery code -------------------------------------
    #
    # This one first, because it does not care what the clock says — the code
    # that turned 2FA on has spent its step, and a fresh TOTP in the same
    # thirty seconds would be the same six digits and rightly refused.
    sign_in_through_the_form @member, password: "password123"
    assert_current_path two_factor_session_path

    find("summary", text: "Lost your phone?").click
    type_into "Recovery code", codes.first
    click_on "Use a recovery code"

    assert_current_path root_path
    sign_out_from_settings

    # --- Back in with a code from the app ---------------------------------
    travel 1.minute

    sign_in_through_the_form @member, password: "password123"
    assert_current_path two_factor_session_path

    type_into "Six-digit code", Totp.new(secret).at(Time.current)
    click_on "Sign in"

    assert_current_path root_path

    # And the recovery code it got in with first is spent.
    assert_equal RecoveryCode::COUNT - 1, @member.recovery_codes.unused.count
  end

  test "a wrong code says so and does not sign anybody in" do
    @member.enable_two_factor!(secret: Totp.random_secret, step: 1)

    sign_in_through_the_form @member, password: "password123"
    assert_current_path two_factor_session_path

    type_into "Six-digit code", "000000"
    click_on "Sign in"

    assert_text "That code didn't work."
    assert_current_path two_factor_session_path
  end

  private
    # Typed, then read back. Headless Chrome drops keystrokes into these
    # fields, HTML5 `required` then blocks submission with no request made,
    # and it looks like a form that did nothing — see CLAUDE.md.
    def type_into(label, value)
      fill_in label, with: value
      assert_field label, with: value
    end

    # From the DOM's textContent rather than Capybara's rendered text: the
    # provisioning URI is set to break anywhere, and rendered text is allowed
    # to have whitespace put into it where it wrapped.
    def secret_on_the_page
      page_text[/secret=([A-Z2-7]{32})/, 1]
    end

    def recovery_codes_on_the_page
      page_text.scan(/[A-Z2-7]{4} [A-Z2-7]{4} [A-Z2-7]{4} [A-Z2-7]{4}/)
    end

    def page_text = page.evaluate_script("document.body.textContent")

    # Settings carries two sign-outs — the masthead's and the one in
    # "Elsewhere", which is there for the phone shells that draw no masthead —
    # so the shared helper's `click_on "Sign out"` is ambiguous here.
    def sign_out_from_settings
      visit settings_path
      click_on "Sign out", match: :first

      assert_current_path new_session_path, wait: 5
    end
end
