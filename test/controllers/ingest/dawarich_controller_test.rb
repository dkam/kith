require "test_helper"

# What the Dawarich app is told. Its server's answers are the reference
# (github.com/Freika/dawarich, app/controllers/api/v1/), with every location
# taken out of them.
class Ingest::DawarichControllerTest < ActionDispatch::IntegrationTest
  KEY = "fionas_phone-key"

  POINTS = {
    locations: [ {
      type: "Feature",
      geometry: { type: "Point", coordinates: [ 144.963058, -37.813629 ] },
      properties: { timestamp: "2026-10-27T08:00:00Z", speed: 1.5, horizontal_accuracy: 5 }
    } ]
  }.freeze

  # --- Both prefixes, until we know which the app keeps ----------------------

  test "health answers without a key, at both prefixes" do
    %w[ /dawarich/api/v1/health /api/v1/health ].each do |path|
      get path

      assert_response :success
      assert_equal({ "status" => "ok" }, response.parsed_body)
      assert_equal "Hey, I'm alive!", response.headers["X-Dawarich-Response"]
      assert_equal Ingest::DawarichController::DAWARICH_VERSION, response.headers["X-Dawarich-Version"]
    end
  end

  test "health says when the key it was handed is a good one, as Dawarich does" do
    get "/dawarich/api/v1/health", params: { api_key: KEY }

    assert_equal "Hey, I'm alive and authenticated!", response.headers["X-Dawarich-Response"]
  end

  test "users/me says who the key belongs to, and no more than the app needs" do
    get "/dawarich/api/v1/users/me", headers: bearer

    assert_response :success
    user = response.parsed_body["user"]
    assert_equal location_keys(:fionas_phone).id, user["id"]
    assert_equal members(:fiona).email_address, user["email"]
    assert_equal({ "reverse_geocoding" => false, "family" => false, "achievements" => false },
      response.parsed_body["features"])
  end

  test "a points upload is answered with none of the points in it" do
    post "/api/v1/points", params: POINTS.to_json, headers: bearer.merge(json)

    assert_response :success
    assert_equal({ "data" => [] }, response.parsed_body)
  end

  # --- The key ----------------------------------------------------------------

  test "the key arrives as a bearer header, as Basic auth's password, or as api_key" do
    get "/dawarich/api/v1/users/me", headers: bearer
    assert_response :success

    get "/dawarich/api/v1/users/me", headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("fiona", KEY) }
    assert_response :success

    get "/dawarich/api/v1/users/me", params: { api_key: KEY }
    assert_response :success
  end

  test "a missing, unknown, revoked or expired key gets 401" do
    get "/dawarich/api/v1/users/me"
    assert_response :unauthorized

    get "/dawarich/api/v1/users/me", headers: bearer("nosuchkeyatall0000000000")
    assert_response :unauthorized

    location_keys(:bobs_phone).destroy
    get "/dawarich/api/v1/users/me", headers: bearer("bobs_phone-key")
    assert_response :unauthorized

    location_keys(:fionas_phone).update_columns(created_at: 1.year.ago, last_used_at: 181.days.ago)
    post "/dawarich/api/v1/points", params: POINTS.to_json, headers: bearer.merge(json)
    assert_response :unauthorized
  end

  # The key outlives the second factor it was made behind: turning 2FA off
  # closes the life log, and the key stops working with it.
  test "a good key gets 401 too when its member has turned two-factor sign-in off" do
    members(:fiona).disable_two_factor!

    get "/dawarich/api/v1/users/me", headers: bearer
    assert_response :unauthorized

    post "/dawarich/api/v1/points", params: POINTS.to_json, headers: bearer.merge(json)
    assert_response :unauthorized
  end

  test "using a key records that it was used" do
    assert_nil location_keys(:fionas_phone).last_used_at

    get "/dawarich/api/v1/users/me", headers: bearer

    assert_not_nil location_keys(:fionas_phone).reload.last_used_at
  end

  # --- Nothing else opens these, and these open nothing else -------------------

  test "a signed-in browser session does not open them" do
    sign_in_as members(:fiona)

    get "/dawarich/api/v1/users/me"

    assert_response :unauthorized
  end

  test "an MCP token does not open them" do
    get "/dawarich/api/v1/users/me", headers: bearer(mcp_tokens(:alice_reader).token)
    assert_response :unauthorized

    get "/dawarich/api/v1/users/me", params: { api_key: mcp_tokens(:alice_reader).token }
    assert_response :unauthorized
  end

  test "a location key opens nothing else in the app" do
    post mcp_url(token: KEY), params: { jsonrpc: "2.0", id: 1, method: "tools/list" }.to_json, headers: json
    assert_response :not_found

    post mcp_url, params: { jsonrpc: "2.0", id: 1, method: "tools/list" }.to_json, headers: bearer.merge(json)
    assert_response :not_found

    get settings_url, headers: bearer
    assert_redirected_to new_session_url

    get root_url, params: { api_key: KEY }
    assert_redirected_to new_session_url
  end

  # --- What the app asks for that Kith does not answer -------------------------

  test "anything else under either prefix is a 404, with or without a key" do
    [ "/dawarich/api/v1/points", "/api/v1/settings", "/dawarich/api/v1/points/7", "/dawarich/users/sign_in" ].each do |path|
      get path, headers: bearer
      assert_response :not_found, path
    end

    delete "/api/v1/points/7"
    assert_response :not_found
  end

  private
    def bearer(key = KEY) = { "Authorization" => "Bearer #{key}" }
    def json = { "CONTENT_TYPE" => "application/json" }
end
