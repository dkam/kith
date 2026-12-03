require "application_system_test_case"

# Guards ClearTheAppsOriginRatherThanStar in ApplicationSystemTestCase. Between
# tests the browser has to forget the last one's session cookie and local
# storage; if it stops doing so, nothing errors — tests simply start signed in
# as whoever came before, and pass or fail for reasons that are not theirs.
class TestIsolationTest < ApplicationSystemTestCase
  test "resetting the browser forgets the session cookie and local storage" do
    sign_in_as members(:alice)
    assert_no_current_path new_session_path
    page.execute_script("localStorage.setItem('left-behind', 'yes')")

    Capybara.reset_sessions!

    visit root_path
    assert_current_path new_session_path
    assert_nil page.evaluate_script("localStorage.getItem('left-behind')")
  end
end
