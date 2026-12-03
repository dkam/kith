# A person with credentials on this instance. Their public identity — handle,
# display name, avatar, discoverability — lives on their Actor, so that posts,
# follows and comments can point at local and remote people alike.
class Member < ApplicationRecord
  has_secure_password

  # The authenticator app's shared secret. Columns rather than a `credentials`
  # row because a member holds one authenticator, and a second factor is a
  # condition on the password rather than a credential beside it. Passkeys are
  # the other shape — several per member, each a way in on its own — and they
  # get their own table when they land.
  encrypts :otp_secret

  belongs_to :actor, class_name: "LocalActor"
  belongs_to :inviter_member, class_name: "Member", optional: true

  has_many :sessions, dependent: :destroy
  has_many :recovery_codes, dependent: :delete_all
  has_many :issued_invites, class_name: "Invite", foreign_key: :inviter_member_id, dependent: :destroy
  has_one :claimed_invite, class_name: "Invite", foreign_key: :claimed_by_member_id, dependent: :nullify
  has_many :feed_items, dependent: :delete_all
  has_many :mcp_tokens, dependent: :destroy
  has_many :location_keys, dependent: :delete_all
  has_many :notifications, dependent: :delete_all
  has_many :sources, dependent: :destroy
  has_many :strava_imports, dependent: :destroy
  has_many :invited_members, class_name: "Member", foreign_key: :inviter_member_id, dependent: :nullify

  accepts_nested_attributes_for :actor

  # What a member may *do* to this instance. Deliberately not what they may
  # *see*: that is Visibility, and a role never widens it. The powers each rank
  # carries are spelled out in Authority, which is the only thing that should
  # be asking about them.
  #
  # Ranked, so every role carries what the one below it carries, with gaps left
  # for a rank we have not needed yet.
  enum :role, { member: 0, moderator: 5, admin: 10, owner: 20 },
    default: :member, validate: { message: "is not a valid role" }

  # How this member's rides are trimmed — see Track::Trim. The offset is drawn
  # once, at random, and never again: a re-drawn offset is a second set of cut
  # points around a second centre, and the two together point at home. The
  # radius may change: the offset is in metres, so the new circles share the old
  # centre. A shared copy is frozen, so a new radius reaches only rides first
  # shared after it.
  attribute :trim_bearing_deg, default: -> { SecureRandom.random_number * 360 }
  attribute :trim_offset_m, default: -> { 125 + SecureRandom.random_number * 125 }
  attr_readonly :trim_bearing_deg, :trim_offset_m

  # Half-signed-in: a correct password, and the code still to come. It lives
  # for five minutes in the Rails session and nowhere else — it is emphatically
  # not a Session, and nothing behind `require_authentication` opens on it.
  #
  # Keyed on the password salt, the way Rails keys its own password-reset
  # token, which buys one rule for free: changing the password drops any
  # pending token in flight, so a reset cannot be used to walk past the code
  # page.
  #
  # And keyed on the count of wrong answers, which makes each token good for
  # exactly one answer. A wrong one moves the count, and every token issued
  # before it stops matching — including the copy of the cookie somebody kept
  # so as to send it again with the next guess.
  generates_token_for :two_factor, expires_in: 5.minutes do
    [ password_salt&.last(10), otp_failed_attempts ]
  end

  normalizes :email_address, with: ->(e) { e.to_s.strip.downcase }
  normalizes :time_zone, with: ->(name) { name.presence }

  validates :email_address, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }, uniqueness: true
  validates :password, length: { minimum: 8 }, allow_nil: true
  # Optional: nobody has to tell Kith where they are, and until they do they
  # read the instance's clock. Validated because a name that is not a zone
  # would otherwise take down every request the member made.
  validates :time_zone, inclusion: { in: ActiveSupport::TimeZone::MAPPING.keys, message: "is not a time zone Kith knows" },
    allow_nil: true
  validates :trim_radius_m, numericality: { only_integer: true, greater_than: 0 }
  validate :an_owner_remains, on: :update

  delegate :handle, :display_name, :discoverable, to: :actor

  # The whole of it. No boolean beside the timestamp: two facts that can
  # disagree is how "enabled, with no secret" happens.
  def two_factor? = otp_enabled_at.present?

  # True once per code. Accepting one moves `otp_last_step` forward, which is
  # what stops the same six digits being spent twice inside the thirty seconds
  # they are otherwise valid for — see Totp#verify.
  #
  # The move is one conditional UPDATE rather than a read and then a write.
  # Two requests carrying the same code at the same moment both read the old
  # step, and both would pass a check made in Ruby; only one of them can be
  # the row that the database moves forward.
  def verify_otp(code)
    return false if otp_secret.blank?

    step = Totp.new(otp_secret).verify(code, after_step: otp_last_step)
    return false unless step

    moved = self.class.where(id: id)
      .where("otp_last_step IS NULL OR otp_last_step < ?", step)
      .update_all(otp_last_step: step, updated_at: Time.current)
    return false unless moved == 1

    self[:otp_last_step] = step
    clear_attribute_changes([ :otp_last_step ])
    true
  end

  # A wrong answer at the code page, counted in the database: see
  # `otp_failed_attempts` in the migration that added it. The increment is
  # atomic, so two guesses sent at once are both counted, and the member is
  # read back afterwards, so the count the caller decides on — and the next
  # token, which is keyed on it — is the one the next request will see.
  def missed_second_factor!
    increment!(:otp_failed_attempts)
    reload.otp_failed_attempts
  end

  # `step` is the step of the code that confirmed setup, stored so that the
  # same code cannot then open a session — confirming is a use, and a used
  # code is spent.
  #
  # Every other session ends, because turning on a second factor is something
  # you do when you are not sure who else is signed in as you. Returns the
  # recovery codes, which exist in plaintext only here.
  def enable_two_factor!(secret:, step:, keeping: nil)
    codes = nil

    transaction do
      update!(otp_secret: secret, otp_enabled_at: Time.current, otp_last_step: step)
      codes = RecoveryCode.replace_all_for!(self)
      (keeping ? sessions.where.not(id: keeping.id) : sessions).destroy_all
    end

    codes
  end

  # The codes go with the secret. Leaving them behind would mean a member who
  # turned 2FA off and on again had ten strings in the database that used to
  # open their account and no longer appear anywhere.
  def disable_two_factor!
    transaction do
      recovery_codes.delete_all
      update!(otp_secret: nil, otp_enabled_at: nil, otp_last_step: nil)
    end
  end

  # Where this member reads from, falling back to the instance's own clock.
  # ActiveSupport::TimeZone[] is asked rather than trusted: a zone saved before
  # the validation existed, or written straight to the column, must not be able
  # to break a page.
  def zone = ActiveSupport::TimeZone[time_zone.to_s] || Time.zone

  def trim = Track::Trim.new(radius_m: trim_radius_m, bearing_deg: trim_bearing_deg, offset_m: trim_offset_m)

  # Ranks compare, so `administers?` is true of the owner as well as an admin.
  # Ask these rather than `admin?`: a check written against one exact role is a
  # check that forgets about everyone above it.
  def rank = self.class.rank_of(role)
  def outranks?(other_role) = rank > self.class.rank_of(other_role)
  def moderates? = rank >= self.class.rank_of(:moderator)
  def administers? = rank >= self.class.rank_of(:admin)

  # How much of their allowance a member has spent, and how much is left. An
  # invite that expired unclaimed costs nothing: it brought nobody in and now
  # never will. Lowering an allowance below what is already spent leaves zero
  # rather than a negative, because it cannot take anybody back out again.
  def invites_spent = issued_invites.counting_against_allowance.count
  def invites_left = [ invite_allowance - invites_spent, 0 ].max

  # -1 for anything that is not a role at all, so an unknown name can never
  # come out looking like a rank that somebody outranks.
  def self.rank_of(name) = roles.fetch(name.to_s, -1)
  # Password resets can also happen in the console, which needs no relay: an
  # instance with no SMTP_* has no mail to send them by, and for a few dozen
  # friends the operator is reachable anyway.
  #
  #   Member.reset_password! "alice@example.com"   # => a new random password
  #   Member.reset_password! "@alice", "correct horse battery staple"
  #
  # Takes an email address or a handle, and makes a password up if you do not
  # give it one. Returns the new password, so the console prints it.
  def self.reset_password!(identifier, password = nil)
    find_by_identifier!(identifier).reset_password!(password)
  end

  # The last way in when the phone is gone and the recovery codes went with
  # it, and the reason there is no self-service account recovery: reading the
  # server's console is already the highest credential this instance has.
  #
  #   Member.disable_two_factor! "alice@example.com"
  #   Member.disable_two_factor! "@alice"
  #
  # Signs them out everywhere as well, because 2FA is usually being turned off
  # for one of two reasons and one of them is that the account is not theirs
  # any more.
  def self.disable_two_factor!(identifier)
    find_by_identifier!(identifier).tap do |member|
      member.disable_two_factor!
      member.sessions.destroy_all
    end
  end

  # Whichever of the two things the operator has to hand: the address they mail
  # the person at, or the handle they know them by.
  def self.find_by_identifier!(identifier)
    given = identifier.to_s.strip.downcase.delete_prefix("@")

    find_by(email_address: given) ||
      LocalActor.find_by(handle: given)&.member ||
      raise(ActiveRecord::RecordNotFound, "No member with the email address or handle #{identifier.inspect}")
  end

  # Signs the member out everywhere as well, because a password is usually
  # being reset for one of two reasons, and one of them is that somebody else
  # knows the old one.
  def reset_password!(password = nil)
    password ||= SecureRandom.alphanumeric(24)

    update!(password: password, password_confirmation: password)
    sessions.destroy_all

    password
  end

  # The only way a member is created outside the first-member rake task: by
  # claiming an invite. The member, its actor and the spending of the invite
  # all happen in one transaction, so a failure anywhere leaves nothing behind
  # and does not burn the invite.
  #
  # Returns the member, persisted on success and carrying errors on failure.
  def self.claim(invite, handle:, display_name:, email_address:, password:, password_confirmation:)
    member = new(email_address:, password:, password_confirmation:, inviter_member: invite.inviter_member)
    member.build_actor(type: "LocalActor", handle: handle, display_name: display_name.presence || handle)

    transaction do
      member.save!
      invite.claim!(member)
    rescue ActiveRecord::RecordInvalid => e
      # claim! lost the race for an invite someone else just spent.
      member.errors.add(:base, "That invite has been used already, or has expired.") if e.record == invite
      raise ActiveRecord::Rollback
    end

    member
  end

  # The other way in, and only while nobody has taken it: whoever can read the
  # setup code off the server's console. The first member has no inviter.
  #
  # The emptiness check and the insert are not atomic — SQLite has no row to
  # lock before the first one exists — but the only person who can lose that
  # race is someone who already holds the console code, which is to say the
  # operator, twice.
  def self.create_first(handle:, display_name:, email_address:, password:, password_confirmation:)
    member = new(email_address:, password:, password_confirmation:, role: :owner)
    member.build_actor(type: "LocalActor", handle: handle, display_name: display_name.presence || handle, discoverable: :members)

    if exists?
      member.errors.add(:base, "Kith already has a member. Ask them for an invite.")
    else
      member.save
    end

    member
  end

  private
    # Kith can hold two owners; it cannot hold none. Stepping down is fine once
    # somebody else has the keys. This is a validation rather than a
    # `before_destroy` on purpose: `Member.destroy_all` from the console is the
    # operator resetting the instance, not an owner being locked out of it.
    def an_owner_remains
      return unless role_changed? && role_was == "owner"
      return if self.class.owner.where.not(id: id).exists?

      errors.add(:role, "would leave Kith with no owner")
    end
end
