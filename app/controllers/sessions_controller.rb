class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "Try again later." }

  def new
  end

  # A correct password is the whole of signing in for most members, and half of
  # it for a member who holds an authenticator. The half case creates no
  # Session: see start_two_factor_for.
  def create
    if member = Member.authenticate_by(params.permit(:email_address, :password))
      if member.two_factor?
        start_two_factor_for member
        redirect_to two_factor_session_path
      else
        start_new_session_for member
        redirect_to after_authentication_url
      end
    else
      redirect_to new_session_path, alert: "Try another email address or password."
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end
