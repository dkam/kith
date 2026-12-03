# The way back in when the phone is gone. Ten of them, shown once at setup,
# each good for exactly one sign-in.
#
# Beyond these, there is no self-service recovery: an admin turns 2FA off from
# the console with `Member.disable_two_factor!`, the way a password is reset
# there. A "recover my account" flow that an attacker can reach is a second
# door into the thing the first door was locked for.
class RecoveryCode < ApplicationRecord
  COUNT = 10
  # Eighty bits, as sixteen base32 characters. Enough that guessing is not a
  # strategy, short enough to read off a screen and type back.
  BYTES = 10
  LENGTH = 16
  GROUP = 4

  belongs_to :member

  scope :unused, -> { where(used_at: nil) }

  class << self
    # Replaces every code the member holds, and returns the plaintext — the
    # only moment it exists anywhere. Nothing stores it; the page shows it once
    # and the digests are all that is left afterwards.
    def replace_all_for!(member)
      codes = Array.new(COUNT) { Totp::Base32.encode(SecureRandom.bytes(BYTES)) }
      now = Time.current

      transaction do
        member.recovery_codes.delete_all
        member.recovery_codes.insert_all!(
          codes.map { |code| { digest: digest_of(code), created_at: now, updated_at: now } }
        )
      end

      codes
    end

    # True once per code, and false for everything else — a code belonging to
    # somebody else included, because the lookup is scoped to the member rather
    # than asking the whole table whether the string is a code.
    #
    # Finding the code and spending it are one UPDATE, so two requests carrying
    # the same code at the same moment cannot both find it unused.
    def claim!(member, given)
      code = normalize(given)
      return false unless code.length == LENGTH

      member.recovery_codes.unused.where(digest: digest_of(code))
        .update_all(used_at: Time.current, updated_at: Time.current) == 1
    end

    # How a code is shown, and therefore how it comes back: in fours, because
    # that is how anybody reads sixteen characters off a screen.
    def readable(code) = normalize(code).scan(/.{1,#{GROUP}}/).join(" ")

    private
      # A plain SHA-256. Unlike a password, this is eighty bits nobody chose,
      # so there is no dictionary for bcrypt's cost to be slowing down — and
      # ten of them are checked on every attempt.
      def digest_of(code) = OpenSSL::Digest::SHA256.hexdigest(normalize(code))

      def normalize(given) = given.to_s.upcase.delete("^#{Totp::Base32::ALPHABET}")
  end
end
