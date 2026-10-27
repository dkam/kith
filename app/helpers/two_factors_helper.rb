module TwoFactorsHelper
  # Drawn here, in Ruby, rather than fetched from anywhere. The provisioning
  # URI contains the shared secret, so it must never be the `src` of an image:
  # that would put the secret in a URL, and a URL ends up in access logs,
  # Referer headers and a browser's history. Same rule as MediaHelper's, for
  # the same reason.
  #
  # Always on a white panel, whatever the theme. A QR code is read as dark
  # modules on a light ground, and a black path on Kith's dark background is a
  # square nothing can scan.
  def otp_qr_code(uri)
    svg = RQRCode::QRCode.new(uri, level: :m).as_svg(
      module_size: 5, use_path: true, viewbox: true, standalone: true,
      svg_attributes: {
        role: "img",
        "aria-label": "Scan this with your authenticator app",
        class: "h-44 w-44"
      }
    )

    # rqrcode writes the prolog a standalone .svg file needs. This one goes
    # inline into an HTML document, where a prolog is not allowed.
    raw svg.sub(/\A<\?xml.*?\?>/, "")
  end
end
