require "test_helper"

# Where a member has been must never be written to the log.
#
# Rails logs every request's parameters, and for a location app the parameters
# are the points: a JSON body is parsed and printed on the Parameters line
# before any of Kith's own code has run. config.filter_parameters is what
# stops it, and this is the test that it does — sentinel coordinates, times,
# network names and keys go up through every way in, and none of them may come
# back out of the log.
class LifeLogLoggingTest < ActionDispatch::IntegrationTest
  LAT = 12.345671
  LON = 98.765437
  TST = 1_761_555_555
  WHEN = Time.at(TST).utc.iso8601
  KEY = "alices_phone-key"

  SENTINELS = [
    LAT.to_s, LON.to_s, TST.to_s, WHEN,
    "SentinelWifi", "a1:b2:c3:d4:e5:f6", "SentinelHome", "SentinelRegionId",
    "owntracks/sentinel/phone", "Zq7Tid", KEY
  ].freeze

  # Overland's shape, which the Dawarich app sends too.
  OVERLAND = {
    locations: [ {
      type: "Feature",
      geometry: { type: "Point", coordinates: [ LON, LAT ] },
      properties: { timestamp: WHEN, altitude: 31, speed: 1.5, horizontal_accuracy: 5,
                    wifi: "SentinelWifi", device_id: "Zq7Tid", battery_level: 0.8 }
    } ],
    trip: { current_location: { type: "Feature", geometry: { type: "Point", coordinates: [ LON, LAT ] } } }
  }.freeze

  OWNTRACKS = {
    _type: "location", lat: LAT, lon: LON, tst: TST, created_at: TST, acc: 5, alt: 31, vel: 5,
    SSID: "SentinelWifi", BSSID: "a1:b2:c3:d4:e5:f6", topic: "owntracks/sentinel/phone", tid: "Zq7Tid",
    inregions: [ "SentinelHome" ], inrids: [ "SentinelRegionId" ]
  }.freeze

  test "points sent by the Dawarich app never reach the log" do
    log = capturing_the_log do
      post "/dawarich/api/v1/points", params: OVERLAND.to_json,
        headers: { "CONTENT_TYPE" => "application/json", "Authorization" => "Bearer #{KEY}" }
      assert_response :success

      post "/api/v1/points?api_key=#{KEY}", params: OVERLAND.to_json, headers: { "CONTENT_TYPE" => "application/json" }
      assert_response :success
    end

    assert_match(/Parameters:/, log, "nothing was captured, so nothing has been tested")
    assert_nothing_identifying log
  end

  test "OwnTracks' fields never reach the log, wherever they are sent" do
    log = capturing_the_log do
      post "/dawarich/api/v1/owntracks/points?api_key=#{KEY}", params: OWNTRACKS.to_json,
        headers: { "CONTENT_TYPE" => "application/json" }
    end

    assert_match(/Parameters:/, log, "nothing was captured, so nothing has been tested")
    assert_nothing_identifying log
  end

  test "a read the app asks for is logged as its method and path, and nothing more" do
    log = capturing_the_log do
      get "/api/v1/points?api_key=#{KEY}&min_latitude=#{LAT}&min_longitude=#{LON}"
      assert_response :not_found
    end

    assert_match %r{Dawarich app asked for GET /api/v1/points$}, log
    assert_nothing_identifying log
  end

  private
    def capturing_the_log
      io = StringIO.new
      capture = ActiveSupport::Logger.new(io, level: :debug)
      Rails.logger.broadcast_to(capture)

      yield

      io.string
    ensure
      Rails.logger.stop_broadcasting_to(capture)
    end

    def assert_nothing_identifying(log)
      SENTINELS.each do |sentinel|
        refute_includes log, sentinel, "#{sentinel.inspect} reached the log"
      end
    end
end
