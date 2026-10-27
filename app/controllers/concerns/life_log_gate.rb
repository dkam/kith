# The life log's pages exist only for a member it is open to. For anybody else
# they are the same 404 as a page that was never built.
module LifeLogGate
  extend ActiveSupport::Concern

  included do
    before_action :require_life_log
  end

  private
    def require_life_log
      head :not_found unless LifeLog.open_to?(current_member)
    end
end
