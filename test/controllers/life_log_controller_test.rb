require "test_helper"

class LifeLogControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as members(:fiona) }

  test "a member's own keys, and nobody else's" do
    get settings_life_log_url

    assert_response :success
    assert_select "#" + ActionView::RecordIdentifier.dom_id(location_keys(:fionas_phone))
    assert_select "#" + ActionView::RecordIdentifier.dom_id(location_keys(:bobs_phone)), count: 0
    assert_no_match "Bob's phone", response.body
  end

  test "a key is shown once, on the page after it is made, and never again" do
    post settings_life_log_keys_url, params: { location_key: { name: "Dawarich on my phone" } }
    follow_redirect!

    key = members(:fiona).location_keys.find_by!(name: "Dawarich on my phone")
    shown = css_select("#new_location_key").first&.[]("value")
    assert_not_nil shown, "the new key was not on the page"
    assert_equal key, LocationKey.authenticate(shown)

    get settings_life_log_url
    assert_select "#new_location_key", count: 0
    assert_no_match shown, response.body
  end

  test "a key must be named" do
    assert_no_difference -> { LocationKey.count } do
      post settings_life_log_keys_url, params: { location_key: { name: "" } }
    end
    assert_redirected_to settings_life_log_url
  end

  test "revoking a key stops it working" do
    delete settings_life_log_key_url(location_keys(:fionas_phone))

    assert_redirected_to settings_life_log_url
    assert_nil LocationKey.authenticate("fionas_phone-key")
  end

  test "somebody else's key is not found, and stays" do
    delete settings_life_log_key_url(location_keys(:bobs_phone))

    assert_response :not_found
    assert LocationKey.exists?(location_keys(:bobs_phone).id)
  end

  test "settings links to the life log when it is open to the member" do
    get settings_url

    assert_select "a[href=?]", settings_life_log_path
  end

  test "without two-factor sign-in: no page, no link, and no keys made" do
    members(:fiona).disable_two_factor!

    get settings_life_log_url
    assert_response :not_found

    assert_no_difference -> { LocationKey.count } do
      post settings_life_log_keys_url, params: { location_key: { name: "Sneaky" } }
    end
    assert_response :not_found

    delete settings_life_log_key_url(location_keys(:fionas_phone))
    assert_response :not_found

    get settings_url
    assert_select "a[href=?]", settings_life_log_path, count: 0
  end

  test "signed out, it is sign-in like every other page" do
    sign_out

    get settings_life_log_url

    assert_redirected_to new_session_url
  end
end
