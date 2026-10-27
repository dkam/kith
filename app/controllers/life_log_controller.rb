# The member's own life log: the keys their apps hold, and the days it covers.
class LifeLogController < ApplicationController
  include LifeLogGate

  def show
    @location_keys = current_member.location_keys.oldest_first
    @new_location_key = LocationKey.new
  end
end
