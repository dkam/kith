# The credential a location app holds: the Dawarich app, Overland or
# OwnTracks, sending a member's whereabouts to their life log.
#
# It opens the life-log endpoints and nothing else. It is not a session, not an
# MCP token and not a device token: none of those opens the life log, and this
# opens nothing they do.
#
# Stored as a SHA-256 digest, unlike McpToken. An MCP endpoint is shown again
# whenever its member asks, because a member pastes the same one into several
# places; nobody ever needs a location key twice, because a second app gets a
# key of its own. So the key is shown once, when it is made, and the database
# could not produce it again if it were asked.
class LocationKey < ApplicationRecord
  # base58, like McpToken: ~140 bits, and nobody types it.
  TOKEN_LENGTH = 24
  NAME_LIMIT = 80

  # Like a device token: an app that stops sending stops being trusted.
  EXPIRES_AFTER = 180.days

  belongs_to :member

  # The key in the clear, only on the object that made it, so the page that
  # made it can show it. It is never read back from the database.
  attr_reader :token

  scope :oldest_first, -> { order(created_at: :asc, id: :asc) }

  before_validation :set_token, on: :create

  validates :name, presence: true, length: { maximum: NAME_LIMIT }
  validates :token_digest, presence: true, uniqueness: true

  # The whole of authentication: whoever presents the key is its member. nil
  # for a key that is blank, unknown, revoked or expired, and the controller
  # answers all four the same way. An expired key is deleted on the way, so it
  # stays expired.
  def self.authenticate(token)
    return nil if token.blank?

    key = find_by(token_digest: digest(token))
    return nil if key.nil?

    if key.expired?
      key.destroy
      return nil
    end

    key
  end

  def self.digest(token) = Digest::SHA256.hexdigest(token)

  def expired?(now = Time.current)
    (last_used_at || created_at) < now - EXPIRES_AFTER
  end

  def touch_last_used
    update_column(:last_used_at, Time.current)
  end

  private
    def set_token
      return if token_digest.present?

      @token = SecureRandom.base58(TOKEN_LENGTH)
      self.token_digest = self.class.digest(@token)
    end
end
