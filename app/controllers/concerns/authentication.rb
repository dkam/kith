module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    helper_method :authenticated?, :current_member, :current_actor, :visibility, :authority
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    def authenticated?
      resume_session.present?
    end

    # Resumes the session first: a controller that allows unauthenticated
    # access still needs to know who is there when someone *is* signed in,
    # because "signed out" and "signed in but not allowed" are different
    # answers from Visibility.
    def current_member
      resume_session&.member
    end

    def current_actor
      current_member&.actor
    end

    # Every read of anyone else's content goes through this.
    def visibility
      @visibility ||= Visibility.new(current_actor)
    end

    # Every act on somebody else's content goes through this. It asks
    # Visibility on the way, so it can never grant a read.
    def authority
      @authority ||= Authority.new(current_member)
    end

    def require_authentication
      resume_session || request_authentication
    end

    def resume_session
      Current.session ||= find_session_by_cookie
    end

    def find_session_by_cookie
      Session.find_by(id: cookies.signed[:session_id]) if cookies.signed[:session_id]
    end

    def request_authentication
      session[:return_to_after_authenticating] = request.url if request.get? || request.head?
      redirect_to new_session_path
    end

    def after_authentication_url
      session.delete(:return_to_after_authenticating) || root_url
    end

    # --- The second factor, before there is a session -----------------------
    #
    # A correct password from a member with 2FA on creates no Session at all.
    # It leaves a token in the Rails session — five minutes, in the encrypted
    # cookie, nothing in the database — and TwoFactorSessionsController is the
    # only thing that reads it.
    #
    # The pending token is deliberately not a Session, and this is the whole
    # point of it: `require_authentication` looks at `cookies.signed[:session_id]`
    # and nothing else, so no page can open halfway through signing in.
    # Giving the password is what buys a fresh set of answers at the code page,
    # so the count of wrong ones starts again here and nowhere else.
    def start_two_factor_for(member)
      member.update_column(:otp_failed_attempts, 0)
      session[:two_factor_token] = member.generate_token_for(:two_factor)
    end

    def pending_two_factor_member
      token = session[:two_factor_token]

      Member.find_by_token_for(:two_factor, token) if token.present?
    end

    def forget_two_factor
      session.delete(:two_factor_token)
    end

    def start_new_session_for(member)
      member.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
        Current.session = session
        cookies.signed.permanent[:session_id] = { value: session.id, httponly: true, same_site: :lax }
      end
    end

    # The Rails session goes too. It belongs to the browser rather than to the
    # member, so whatever was left in it — a half-finished authenticator setup,
    # with its secret — would otherwise be waiting for whoever signs in next.
    def terminate_session
      Current.session.destroy
      Current.session = nil
      cookies.delete(:session_id)
      reset_session
    end
end
