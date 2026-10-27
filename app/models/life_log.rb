# Where a member has been, sent by an app on their phone: the one door into the
# life log and the one door out of it.
#
# Owner only. Nothing else reads it: no feed, no MCP tool, no API read, no
# export. When sharing comes, it goes through the sharing gate
# (docs/phase-two.md → Fitness) and not round it.
class LifeLog
  class << self
    # Whether this member may keep a life log at all. Every life-log endpoint
    # and the settings page ask this first.
    #
    # Only when the points can be encrypted, because they are never stored
    # otherwise. And only behind two-factor sign-in, because a password alone
    # is too little to stand between somebody and a record of everywhere a
    # member has been. Two-factor sign-in is #8, and until it lands
    # config.x.life_log_without_two_factor stands in for it, in development and
    # test only — #8 replaces it with member.two_factor?.
    def open_to?(member)
      return false if member.nil?
      return false unless encryption_configured?

      Rails.application.config.x.life_log_without_two_factor == true
    end

    private
      def encryption_configured?
        config = ActiveRecord::Encryption.config
        config.primary_key.present? && config.key_derivation_salt.present?
      rescue ActiveRecord::Encryption::Errors::Configuration
        false
      end
  end
end
