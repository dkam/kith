# The second half of signing in, for a member who holds an authenticator.
#
# Everything here hangs off the pending token a correct password left in the
# Rails session. That token is emphatically **not** a Session: nothing behind
# `require_authentication` opens on it, which is the difference between a
# second factor and a page you click past.
class TwoFactorSessionsController < ApplicationController
  # Five wrong answers and the password has to be given again. The counter
  # lives in the Rails session, which anybody can clear — but clearing it
  # drops the pending token out of the same cookie, so the price of a fresh
  # five is re-entering the password, which is what the rate limit below is
  # counting.
  MAX_ATTEMPTS = 5

  allow_unauthenticated_access
  before_action :require_pending_two_factor
  rate_limit to: 10, within: 3.minutes, only: :create,
    with: -> { redirect_to new_session_path, alert: "Try again later." }

  def new
  end

  def create
    return finish_signing_in if correct_answer?

    record_wrong_answer

    if attempts_spent?
      forget_two_factor
      redirect_to new_session_path, alert: "Too many wrong codes. Sign in again."
    else
      redirect_to two_factor_session_path, alert: "That code didn't work."
    end
  end

  private
    def require_pending_two_factor
      @member = pending_two_factor_member

      redirect_to new_session_path unless @member
    end

    # Six digits from the app, or one of the ten recovery codes. Both fields
    # are named `otp_…` so that the `:otp` already in filter_parameters keeps
    # them out of the log — rename either one and second factors start being
    # written down.
    def correct_answer?
      if params[:otp_code].present?
        @member.verify_otp(params[:otp_code])
      elsif params[:otp_recovery_code].present?
        RecoveryCode.claim!(@member, params[:otp_recovery_code])
      else
        false
      end
    end

    # The pending token goes before the session is created, so that a failure
    # anywhere after this point leaves nothing half-open.
    def finish_signing_in
      member = @member
      forget_two_factor
      start_new_session_for member

      redirect_to after_authentication_url
    end

    def record_wrong_answer
      session[:two_factor_attempts] = attempts + 1
    end

    def attempts = session[:two_factor_attempts].to_i
    def attempts_spent? = attempts >= MAX_ATTEMPTS
end
