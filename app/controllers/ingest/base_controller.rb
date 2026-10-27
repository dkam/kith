# Where a location app sends a member's whereabouts. Every life-log endpoint
# descends from this, and nothing else does.
#
# Like McpController, this is ActionController::API: no session is resumed even
# when a cookie is present, no CSRF token, no view layer. The credential is a
# LocationKey, which opens these endpoints and nothing else in the app — and
# nothing else in the app opens these: not a session, an MCP token or a device
# token.
class Ingest::BaseController < ActionController::API
  # The body is points. Wrapping it would put a second copy of them in params,
  # and so a second copy on the log's Parameters line.
  wrap_parameters false

  before_action :authenticate_location_key

  private
    # A key that is unknown, revoked or expired, and a member the life log is
    # not open to, all get the same 401. Not a 404, as elsewhere in Kith: what
    # a 404 protects is the existence of a record, and the existence of these
    # endpoints is written in the source. An app has to be able to tell "the
    # key is wrong" from "there is nothing here".
    def authenticate_location_key
      return head :unauthorized if location_key.nil?

      location_key.touch_last_used
    end

    # The presented key, if it is good and the life log is open to its member.
    def location_key
      return @location_key if defined?(@location_key)

      # Silenced because the lookup puts the key's digest in a WHERE clause,
      # and development logs SQL. The query string is already filtered:
      # `api_key` is caught by `_key` in config.filter_parameters.
      key = ActiveRecord::Base.logger.silence { LocationKey.authenticate(presented_key) }

      @location_key = (key if key && LifeLog.open_to?(key.member))
    end

    def current_member = location_key.member

    # Whichever the app can send. The header is better wherever the app allows
    # it: a query string lands in the reverse proxy's access log, and Kith
    # cannot stop that.
    def presented_key
      bearer_key || basic_auth_password || params[:api_key]
    end

    def bearer_key
      request.authorization.to_s[/\ABearer\s+(\S+)\z/i, 1]
    end

    # OwnTracks sends HTTP Basic auth: the key is the password, and the user
    # name is whatever the member typed into the app.
    def basic_auth_password
      return unless ActionController::HttpAuthentication::Basic.has_basic_credentials?(request)

      ActionController::HttpAuthentication::Basic.user_name_and_password(request).last.presence
    end
end
