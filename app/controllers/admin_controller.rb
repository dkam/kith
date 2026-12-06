# What an admin decides from: who is here, how the door stands, and what the
# instance is carrying. Read-only. The door, the cap, allowances and roles are
# still set at the console, which is still the highest credential there is;
# this page only shows them.
#
# Admins and owners see it. Everyone else, a moderator included, gets the same
# 404 as a path that does not exist, and so does a signed-out visitor. That is
# why the page allows unauthenticated access: a redirect to the sign-in page
# would say the page is here.
class AdminController < ApplicationController
  allow_unauthenticated_access
  before_action :require_an_administrator
  before_action :no_store

  def show
    @census = Instance::Census.new(current_instance)
    @footprint = Instance::Footprint.new
  end

  private
    # Raised rather than `head :not_found`, so that the 404 is the routing
    # one, page and all, and not merely the same status.
    def require_an_administrator
      raise ActionController::RoutingError, "Not Found" unless authority.administers?
    end
end
