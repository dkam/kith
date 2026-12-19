require "test_helper"

class AdminControllerTest < ActionDispatch::IntegrationTest
  # What a path nobody has drawn answers, status and page both, so that every
  # refusal below can be compared with it rather than with a number.
  def not_there
    get "/no-such-page"
    [ response.status, response.body ]
  end

  # Answered as production answers: with public/404.html. The test
  # environment shows the debug page instead, whose backtrace differs from one
  # request to the next, so no two of its bodies would ever compare equal.
  def as_production
    config = Rails.application.env_config
    was = config["action_dispatch.show_detailed_exceptions"]
    config["action_dispatch.show_detailed_exceptions"] = false
    yield
  ensure
    config["action_dispatch.show_detailed_exceptions"] = was
  end

  test "an admin sees it" do
    sign_in_as members(:ada)

    get admin_url

    assert_response :success
    assert_select "#admin_door", "Open."
    assert_select "#admin_members", Member.count.to_s
    assert_select "#admin_rank_owner", "1"
    assert_select "#admin_rank_admin", "1"
    assert_select "#admin_rank_moderator", "1"
    assert_select "#admin_rank_member", Member.member.count.to_s
    assert_select "#admin_open_invites", "1"
    assert_select "#admin_database_primary"
  end

  test "an owner sees it" do
    sign_in_as members(:alice)

    get admin_url

    assert_response :success
  end

  test "it is never kept by a browser or a cache" do
    sign_in_as members(:ada)

    get admin_url

    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "a moderator gets the same 404 as a page that does not exist" do
    sign_in_as members(:mo)
    as_production do
      expected = not_there

      get admin_url

      assert_equal expected, [ response.status, response.body ]
      assert_response :not_found
    end
  end

  test "a member gets the same 404 as a page that does not exist" do
    sign_in_as members(:bob)
    as_production do
      expected = not_there

      get admin_url

      assert_equal expected, [ response.status, response.body ]
      assert_response :not_found
    end
  end

  test "a signed-out visitor gets the same 404, not a way to the sign-in page" do
    as_production do
      expected = not_there

      get admin_url

      assert_equal expected, [ response.status, response.body ]
      assert_response :not_found
    end
  end

  test "the cap and the door read as kith:invites reads them" do
    Instance.current.update!(member_cap: Member.count, invites_open: true)
    sign_in_as members(:ada)

    get admin_url

    assert_select "#admin_members", "#{Member.count} of #{Member.count}"
    assert_select "#admin_door", Instance.current.closed_because
  end

  test "a closed door says so" do
    Instance.current.update!(invites_open: false)
    sign_in_as members(:ada)

    get admin_url

    assert_select "#admin_door", "Invites are closed."
  end

  test "jobs that do not go through solid_queue are not counted as if they did" do
    sign_in_as members(:ada)

    get admin_url

    assert_select "#admin_jobs"
    assert_select "#admin_jobs_failed", false
  end

  test "it names nobody" do
    sign_in_as members(:ada)

    get admin_url

    page = css_select("main").text
    Member.includes(:actor).find_each do |member|
      refute_includes page, member.email_address
      refute_includes page, "@#{member.handle}"
      refute_includes page, member.actor.display_name
    end
  end

  test "settings links to it for an admin, and for nobody who would be 404ed" do
    sign_in_as members(:ada)
    get settings_url
    assert_select "a[href=?]", admin_path

    sign_in_as members(:mo)
    get settings_url
    assert_select "a[href=?]", admin_path, false
  end
end
