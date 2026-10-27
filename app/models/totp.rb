# Six digits from an authenticator app, RFC 6238 over Ruby's own OpenSSL.
#
# This is the arithmetic and nothing else: it holds no member, reads no column
# and writes nothing. What a member's secret is, and which step they last used,
# belong to Member — see `Member#verify_otp!`, which is the only caller that
# gets to move the clock forward.
#
# No `rotp`. The whole of it is one HMAC and a truncation the RFC spells out,
# and the vectors in `TotpTest` check it against the standard rather than
# against itself.
class Totp
  # SHA-1 is not a choice so much as what authenticator apps implement. It is
  # also not doing any work a stronger hash would do better: the secret is 160
  # bits of HMAC key, and the output is six digits either way.
  ALGORITHM = "SHA1"
  DIGITS = 6
  STEP = 30
  # One step either side, so a phone's clock and the server's need not agree to
  # the second. Two steps is a minute and a half, which is a window rather than
  # an allowance.
  DRIFT = 1
  SECRET_BYTES = 20
  ISSUER = "Kith"

  # RFC 4648 base32, which is what every authenticator app reads and Ruby has
  # no standard library for. Thirty lines, rather than a gem.
  module Base32
    ALPHABET = [ *"A".."Z", *"2".."7" ].join.freeze

    class << self
      def encode(bytes)
        bytes = bytes.to_s.b
        return "" if bytes.empty?

        encoded = bytes.unpack1("B*").scan(/.{1,5}/).map do |chunk|
          ALPHABET[chunk.ljust(5, "0").to_i(2)]
        end.join

        encoded + ("=" * ((8 - (encoded.length % 8)) % 8))
      end

      # Deliberately forgiving about how it arrives. A member reading a secret
      # off the setup page types it in groups of four, in whichever case their
      # keyboard is in, and the padding is noise either way.
      def decode(encoded)
        cleaned = encoded.to_s.upcase.delete("^#{ALPHABET}")
        return "" if cleaned.empty?

        bits = cleaned.each_char.map { |char| ALPHABET.index(char).to_s(2).rjust(5, "0") }.join

        # Trailing bits that do not make up a whole byte are padding, not data.
        [ bits[0, bits.length / 8 * 8] ].pack("B*")
      end
    end
  end

  attr_reader :secret

  def self.random_secret
    Base32.encode(SecureRandom.bytes(SECRET_BYTES))
  end

  def initialize(secret)
    @secret = secret
  end

  # The code an app would be showing at that moment.
  def at(time)
    code_for(step_at(time))
  end

  # The step a correct code belonged to, or nil. The step is the return value
  # rather than `true` because the caller has to store it: see `after_step`.
  #
  # `after_step` is the replay guard. A code at or before the last one accepted
  # is refused, so a code shoulder-read off a phone, or replayed from a form
  # post, is worth nothing the second time — within its thirty seconds it is
  # otherwise still perfectly valid.
  def verify(code, at: Time.current, after_step: nil)
    given = code.to_s.gsub(/\s+/, "")
    return nil unless given.match?(/\A\d{#{DIGITS}}\z/)

    now = step_at(at)

    ((now - DRIFT)..(now + DRIFT)).each do |step|
      next if after_step && step <= after_step
      return step if ActiveSupport::SecurityUtils.secure_compare(code_for(step), given)
    end

    nil
  end

  # What the QR code encodes, and what the member can paste by hand instead.
  # The issuer appears twice on purpose: in the label, which is what an app
  # with no `issuer` support shows in its list, and as the parameter, which is
  # what every app that has one reads.
  def provisioning_uri(label:, issuer: ISSUER)
    query = {
      algorithm: ALGORITHM, digits: DIGITS, issuer: issuer, period: STEP, secret: secret
    }.to_query

    "otpauth://totp/#{ERB::Util.url_encode(issuer)}:#{ERB::Util.url_encode(label)}?#{query}"
  end

  def step_at(time) = time.to_i / STEP

  private
    def code_for(step)
      digest = OpenSSL::HMAC.digest(ALGORITHM, key, [ step ].pack("Q>"))

      # Dynamic truncation, RFC 4226 section 5.3: the low nibble of the last
      # byte says where to read the four bytes from, and the top bit goes so
      # that the result is positive on every platform.
      offset = digest.bytes.last & 0x0F
      binary = digest[offset, 4].unpack1("N") & 0x7FFFFFFF

      format("%0#{DIGITS}d", binary % (10**DIGITS))
    end

    def key = @key ||= Base32.decode(secret)
end
