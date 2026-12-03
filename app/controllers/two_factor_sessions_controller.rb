# The second half of signing in, for a member who holds an authenticator.
#
# Everything here hangs off the pending token a correct password left in the
# Rails session. That token is emphatically **not** a Session: nothing behind
# `require_authentication` opens on it, which is the difference between a
# second factor and a page you click past.
class TwoFactorSessionsController < ApplicationController
  # Five wrong answers and the password has to be given again. The count is
  # `members.otp_failed_attempts`, not anything in the Rails session: that is
  # a cookie, and a cookie can be kept and sent back unchanged with every
  # guess. The pending token is keyed on the count, so each wrong answer
  # spends the token it came with and this controller issues the next one —
  # which leaves a kept cookie good for one answer, not five. The price of a
  # fresh five is the password, and that is what the rate limit on
  # SessionsController#create is counting.
  MAX_ATTEMPTS = 5

  allow_unauthenticated_access
  before_action :require_pending_two_factor
  rate_limit to: 10, within: 3.minutes, only: :create,
    with: -> { redirect_to new_session_path, alert: "Try again later." }

  def new
  end

  def create
    return finish_signing_in if correct_answer?

    if @member.missed_second_factor! >= MAX_ATTEMPTS
      forget_two_factor
      redirect_to new_session_path, alert: "Too many wrong codes. Sign in again."
    else
      # The count moved, so the token this answer came with no longer matches.
      session[:two_factor_token] = @member.generate_token_for(:two_factor)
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
end
