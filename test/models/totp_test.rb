require "test_helper"

# The maths, on its own. RFC 6238 publishes test vectors precisely so that an
# implementation can be checked against something other than itself — a TOTP
# that agrees only with its own `#at` will hand out codes no authenticator app
# recognises, and look perfectly correct doing it.
class TotpTest < ActiveSupport::TestCase
  # RFC 6238 Appendix B's seed: the ASCII "12345678901234567890", which is the
  # 20 bytes SHA-1 wants, written the way a secret is actually stored.
  RFC_SECRET = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"

  # The RFC prints eight digits. Six is `binary mod 10**6`, which is the last
  # six of them, because mod 10**6 of (x mod 10**8) is x mod 10**6.
  RFC_VECTORS = {
    59 => "287082",
    1_111_111_109 => "081804",
    1_111_111_111 => "050471",
    1_234_567_890 => "005924",
    2_000_000_000 => "279037",
    20_000_000_000 => "353130"
  }

  test "the RFC 6238 Appendix B SHA-1 vectors" do
    totp = Totp.new(RFC_SECRET)

    RFC_VECTORS.each do |seconds, expected|
      assert_equal expected, totp.at(Time.at(seconds).utc),
        "RFC 6238 says T=#{seconds} is #{expected}"
    end
  end

  test "the RFC 4648 base32 vectors" do
    {
      "" => "",
      "f" => "MY======",
      "fo" => "MZXQ====",
      "foo" => "MZXW6===",
      "foob" => "MZXW6YQ=",
      "fooba" => "MZXW6YTB",
      "foobar" => "MZXW6YTBOI======"
    }.each do |plain, encoded|
      assert_equal encoded, Totp::Base32.encode(plain), "encoding #{plain.inspect}"
      assert_equal plain, Totp::Base32.decode(encoded), "decoding #{encoded.inspect}"
    end
  end

  test "base32 decoding forgives how a member types a secret out" do
    assert_equal Totp::Base32.decode("MZXW6YTBOI======"),
      Totp::Base32.decode("mzxw 6ytb oi")
  end

  # A phone's clock and a server's clock are never the same to the second, so
  # one step either side is accepted and the second step is not. Without the
  # second half of that sentence, "drift" is just a wider window.
  test "one step of drift either side passes, and two does not" do
    totp = Totp.new(RFC_SECRET)
    now = Time.at(1_111_111_111).utc

    [ -1, 0, 1 ].each do |steps|
      code = totp.at(now + (steps * Totp::STEP))
      assert totp.verify(code, at: now), "#{steps} step(s) away should pass"
    end

    [ -2, 2 ].each do |steps|
      code = totp.at(now + (steps * Totp::STEP))
      assert_nil totp.verify(code, at: now), "#{steps} step(s) away should fail"
    end
  end

  test "verify returns the step the code belongs to, so a caller can remember it" do
    totp = Totp.new(RFC_SECRET)
    now = Time.at(1_111_111_111).utc

    assert_equal 37_037_037, totp.verify(totp.at(now), at: now)
    assert_equal 37_037_036, totp.verify(totp.at(now - Totp::STEP), at: now)
  end

  # The whole point of remembering the step: a code read over someone's
  # shoulder, or off a replayed form post, is worth nothing twice.
  test "a code at or before the last accepted step is refused" do
    totp = Totp.new(RFC_SECRET)
    now = Time.at(1_111_111_111).utc
    code = totp.at(now)

    step = totp.verify(code, at: now)
    assert_equal 37_037_037, step

    assert_nil totp.verify(code, at: now, after_step: step),
      "the same code must not pass twice"
    assert_nil totp.verify(totp.at(now - Totp::STEP), at: now, after_step: step),
      "a code from before the last accepted step must not pass either"
  end

  test "a code from after the last accepted step still passes" do
    totp = Totp.new(RFC_SECRET)
    now = Time.at(1_111_111_111).utc

    assert_equal 37_037_037,
      totp.verify(totp.at(now), at: now, after_step: 37_037_036)
  end

  test "nonsense is refused rather than raising" do
    totp = Totp.new(RFC_SECRET)
    now = Time.at(1_111_111_111).utc

    [ nil, "", "    ", "abcdef", "12345", "1234567", "000000" ].each do |rubbish|
      assert_nil totp.verify(rubbish, at: now), "#{rubbish.inspect} should not pass"
    end
  end

  # Authenticator apps are relaxed about spaces in a typed code, and a member
  # reading six digits off a phone will put one in the middle.
  test "a code is read past the spaces a member types into it" do
    totp = Totp.new(RFC_SECRET)
    now = Time.at(1_111_111_111).utc

    assert totp.verify("050 471", at: now)
  end

  test "a generated secret is 160 bits of base32" do
    secret = Totp.random_secret

    assert_equal 32, secret.length
    assert_match(/\A[A-Z2-7]{32}\z/, secret)
    assert_equal 20, Totp::Base32.decode(secret).bytesize
    assert_not_equal secret, Totp.random_secret
  end

  test "the provisioning URI carries the issuer twice, which is what apps read" do
    uri = Totp.new(RFC_SECRET).provisioning_uri(label: "alice")

    assert_equal "otpauth", URI.parse(uri).scheme
    assert_includes uri, "otpauth://totp/Kith:alice"

    query = URI.decode_www_form(URI.parse(uri).query).to_h
    assert_equal RFC_SECRET, query["secret"]
    assert_equal "Kith", query["issuer"]
    assert_equal "SHA1", query["algorithm"]
    assert_equal "6", query["digits"]
    assert_equal "30", query["period"]
  end

  test "comparison does not leak the code through its own length" do
    # Guards the shape of the comparison rather than its timing: a plain ==
    # against a 6-character string returns early on the first wrong digit.
    source = File.read(Rails.root.join("app/models/totp.rb"))

    assert_includes source, "ActiveSupport::SecurityUtils.secure_compare"
    assert_not_includes source, "code == "
  end
end
