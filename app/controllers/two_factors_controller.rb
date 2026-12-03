# Two-step sign-in, from the member's own settings.
#
# One page with two faces: turn it on, or turn it off. Which one a member sees
# is decided by `two_factor?` and nothing else.
#
# Every response here is `no-store`, because the QR code *is* the secret and
# the recovery codes are shown exactly once. A page a browser kept would be
# the one place either of them was written down.
class TwoFactorsController < ApplicationController
  before_action :no_store
  before_action :require_encryption_keys

  # Both of these check a code, and turning it off checks the password too, so
  # each is a place to guess at one or the other — and the person guessing
  # here already holds a session, which is the case worth worrying about:
  # somebody else's cookie. Counted per member rather than per address,
  # because whoever holds a stolen cookie can change their address and cannot
  # change whose cookie it is.
  rate_limit to: 10, within: 3.minutes, only: %i[ destroy recovery_codes ],
    by: -> { current_member.id },
    with: -> { redirect_to settings_two_factor_path, alert: "Try again later." }

  def new
    if current_member.two_factor?
      @codes_left = current_member.recovery_codes.unused.count
      render :show
    else
      @secret = pending_otp_secret
      @provisioning_uri = Totp.new(@secret).provisioning_uri(label: current_actor.handle)
    end
  end

  # Confirming is a use of the code, so the step it belonged to is stored with
  # the secret — otherwise the six digits that turned 2FA on would also open
  # the next session.
  def create
    secret = shown_otp_secret
    step = secret.present? ? Totp.new(secret).verify(params[:otp_code]) : nil

    if step
      @recovery_codes = current_member.enable_two_factor!(
        secret: secret, step: step, keeping: Current.session
      )
      session.delete(:pending_otp_secret)
      session.delete(:pending_otp_member_id)

      render :recovery_codes
    else
      # The secret stays in the session: a mistyped code should not mean
      # setting the authenticator up again from a new QR code.
      @secret = pending_otp_secret
      @provisioning_uri = Totp.new(@secret).provisioning_uri(label: current_actor.handle)
      flash.now[:alert] = "That code didn't work. Try the one your app is showing now."

      render :new, status: :unprocessable_content
    end
  end

  # Both, not either. The password alone would let anyone who walked up to an
  # unlocked browser take the second factor off; the code alone would let them
  # do it with a phone they had already stolen.
  def destroy
    if !current_member.authenticate(params[:password])
      redirect_to settings_two_factor_path, alert: "That isn't your password."
    elsif !current_member.verify_otp(params[:otp_code])
      redirect_to settings_two_factor_path, alert: "That code didn't work."
    else
      current_member.disable_two_factor!
      redirect_to settings_path, notice: "Two-step sign-in is off."
    end
  end

  # Replacing the codes needs a current one, so that a printout found in a
  # drawer cannot be swapped for a fresh set.
  def recovery_codes
    if current_member.verify_otp(params[:otp_code])
      @recovery_codes = RecoveryCode.replace_all_for!(current_member)

      render :recovery_codes
    else
      redirect_to settings_two_factor_path, alert: "That code didn't work."
    end
  end

  private
    # `members.otp_secret` is encrypted, so turning 2FA on is the first write
    # in Kith that needs AR_ENCRYPTION_* — and those were documented as
    # optional right up until this page existed, because the one encrypted
    # column was never written. Without them the write raises, so this is a
    # reachable state on a real instance rather than a hypothetical one, and a
    # sentence naming the variable beats a 500 naming nothing.
    def require_encryption_keys
      # `has_primary_key?` rather than `primary_key.present?`: the plain reader
      # raises when the credential is missing, which is the thing being
      # checked for.
      return if ActiveRecord::Encryption.config.has_primary_key?

      redirect_to settings_path,
        alert: "Two-step sign-in needs encryption keys this instance hasn't been given. " \
               "Whoever runs it needs to set AR_ENCRYPTION_PRIMARY_KEY and restart."
    end

    # Held in the Rails session until a code confirms it. Not a column: a
    # half-finished setup must not be able to leave a secret on the member
    # that nothing has ever proved the app received.
    #
    # Reused across a reload on purpose. Minting a new one each time would
    # hand out a secret the authenticator has not been shown, and the code the
    # member is squinting at would stop confirming anything.
    #
    # But only for the member it was minted for. The Rails session belongs to
    # the browser, not to whoever is signed in on it, and a session can end
    # without anybody signing out here — a password reset, or 2FA turned on
    # from another device, ends it from elsewhere. Without the owner beside
    # it, the next person to sign in on this browser would be shown the same
    # secret, and whoever abandoned it with the QR code already scanned would
    # hold their second factor.
    def pending_otp_secret
      shown_otp_secret || begin
        session[:pending_otp_member_id] = current_member.id
        session[:pending_otp_secret] = Totp.random_secret
      end
    end

    # The secret this member was shown, and never one minted for anybody else.
    def shown_otp_secret
      session[:pending_otp_secret] if session[:pending_otp_member_id] == current_member.id
    end
end
