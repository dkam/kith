# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  # A direct upload names its file in the request. A Strava export's name is
  # Strava's, and a photo's is often the day it was taken, or a person's name.
  :filename
]

# Where a member has been: the life log's points (#7). Rails prints a request's
# parameters, and for a location app the parameters *are* the points, so the
# fields they arrive in go. The key itself is already caught: `api_key` by
# `_key`, and the header is never logged.
#
# Anchored, because these are short names and a bare /lat/ also matches
# `template`. LifeLogLoggingTest is the guard: it sends sentinel points through
# every way in and looks for them in the log.
Rails.application.config.filter_parameters += [
  # Overland, and the Dawarich app, which speaks Overland. `trip` carries the
  # current and starting locations while Overland is recording a trip.
  /\A(locations|trip|batch)\z/,
  # OwnTracks, which sends one flat object. Its network names and region names
  # place a member as well as a coordinate does — a BSSID is a location in
  # itself, and a region is called "Home".
  /\A(lat|lon|tst|created_at|acc|alt|vel|SSID|BSSID|topic|tid|inregions|inrids|desc)\z/,
  # A read the Dawarich app asks for by area — min_latitude and the like.
  /latitude|longitude/
]
