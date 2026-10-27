# What the Dawarich app needs from a server, answered from Dawarich's own
# server code (github.com/Freika/dawarich, app/controllers/api/v1/). The app
# itself is closed source, so what it actually calls is learned by trying it:
# see #7, Step 1.
#
# Anything the app reads back gets an answer with no location in it.
class Ingest::DawarichController < Ingest::BaseController
  # The server whose API this answers, as Dawarich reports itself.
  DAWARICH_VERSION = "1.18.1"

  skip_before_action :authenticate_location_key, only: %i[ health unknown ]
  # First, so a 401 says who answered it too, as it does from Dawarich.
  prepend_before_action :identify_as_dawarich

  # No key needed, as in Dawarich.
  def health
    render json: { status: "ok" }
  end

  # The least the app needs to know who it is talking to. The id is the key's
  # rather than the member's: it is the app's own login, and Kith never hands
  # out a member id.
  def me
    render json: {
      user: {
        id: location_key.id,
        email: current_member.email_address,
        theme: "light",
        created_at: location_key.created_at,
        updated_at: location_key.updated_at,
        settings: { timezone: current_member.zone.tzinfo.name }
      },
      features: { reverse_geocoding: false, family: false, achievements: false }
    }
  end

  # Step 1 of #7: answered, and nothing stored yet. Dawarich echoes every point
  # it stored back to the app, coordinates and all; Kith answers with none.
  def create_points
    render json: { data: [] }
  end

  # Everything else the app asks for, while we learn what that is. The method
  # and the path are logged, and only those: never the query, a header or the
  # body, because any of them may hold a key or a place.
  def unknown
    logger.info "Dawarich app asked for #{request.request_method} #{request.path}"

    render json: { error: "Not found" }, status: :not_found
  end

  private
    # As Dawarich does, on every answer, health included: the app may well be
    # checking its key this way.
    def identify_as_dawarich
      response.set_header("X-Dawarich-Response", "Hey, I'm alive#{" and authenticated" if location_key}!")
      response.set_header("X-Dawarich-Version", DAWARICH_VERSION)
    end
end
