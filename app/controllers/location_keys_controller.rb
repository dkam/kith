# Making and revoking the keys a member's location apps hold.
class LocationKeysController < ApplicationController
  include LifeLogGate

  # The key is shown on the next page and never again: the database holds only
  # its digest. It rides there in the flash, which lives in the encrypted
  # session cookie for exactly one request.
  def create
    key = current_member.location_keys.build(location_key_params)

    if key.save
      flash[:location_key] = { "id" => key.id, "token" => key.token }
      redirect_to settings_life_log_path, notice: "Key made. Copy it now — Kith can't show it to you again."
    else
      redirect_to settings_life_log_path, alert: key.errors.full_messages.to_sentence
    end
  end

  # Scoped to the member: somebody else's key is not theirs to revoke, and is
  # the same 404 as a key that does not exist.
  def destroy
    current_member.location_keys.find(params[:id]).destroy

    redirect_to settings_life_log_path, notice: "Revoked. The app holding it can't send anything more."
  rescue ActiveRecord::RecordNotFound
    head :not_found
  end

  private
    def location_key_params
      params.expect(location_key: [ :name ])
    end
end
