module HotwireNativeTestHelper
  # What Hotwire Native 1.3 actually sends. The suffix is built by
  # `UserAgent.build` in the iOS library and handed to WKWebView as
  # `applicationNameForUserAgent`, so it lands after the platform token and
  # leaves Safari's own version where `useragent` expects it. This one is not
  # in danger from `allow_browser`; it is here so the test says so.
  IOS_USER_AGENT = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) " \
    "AppleWebKit/605.1.15 (KHTML, like Gecko) Kith/1.0.0 Hotwire Native iOS; " \
    "Turbo Native iOS; bridge-components: []".freeze

  # This one is. An Android WebView reports the version of the System WebView
  # component, which stops updating on an abandoned phone — a perfectly working
  # Android 11 handset says Chrome 108, which is below `:modern`. Without the
  # exemption this is a 406 on every screen of the app.
  ANDROID_USER_AGENT = "Mozilla/5.0 (Linux; Android 11; SM-A105F) " \
    "AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/108.0.5359.128 " \
    "Mobile Safari/537.36 Hotwire Native Android".freeze

  # The same stale WebView with no app around it: still a browser, still turned
  # away. This is what stops the exemption becoming a hole.
  STALE_BROWSER_USER_AGENT = ANDROID_USER_AGENT.sub(" Hotwire Native Android", "").freeze

  def native_headers(user_agent = IOS_USER_AGENT)
    { "User-Agent" => user_agent }
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) do
  include HotwireNativeTestHelper
end
