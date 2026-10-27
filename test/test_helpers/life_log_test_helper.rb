module LifeLogTestHelper
  # Production, as far as the life log can tell: no stand-in for two-factor
  # sign-in, so it is open to nobody.
  def without_two_factor_bypass
    config = Rails.application.config.x
    was = config.life_log_without_two_factor
    config.life_log_without_two_factor = false
    yield
  ensure
    config.life_log_without_two_factor = was
  end
end

ActiveSupport.on_load(:active_support_test_case) do
  include LifeLogTestHelper
end
