require "test_helper"

# The privacy model. Every rule in here is a promise made to a member, so the
# coverage is deliberately exhaustive rather than representative.
#
# The fixture graph:
#
#   alice <-> bob        connected (mutual accepted follows)
#   alice  -> carol      one way; carol does not follow alice back
#   dave   -> alice      requested, not accepted
#   carol  -> dave       rejected
#
#   alice   discoverable: connections_only
#   bob     discoverable: members
#   carol   discoverable: invisible
#   dave    discoverable: connections_only
#   erin    discoverable: internet — follows nobody, is followed by nobody
class VisibilityTest < ActiveSupport::TestCase
  # --- Posts ---------------------------------------------------------------

  test "an author always sees their own post" do
    assert as(:alice).post?(posts(:alice_followers))
  end

  test "an accepted follower sees a followers-only post" do
    assert as(:bob).post?(posts(:alice_followers))
  end

  test "a pending follower sees nothing" do
    refute as(:dave).post?(posts(:alice_followers))
  end

  test "a rejected follower sees nothing" do
    refute as(:carol).post?(posts(:dave_followers))
  end

  test "a stranger sees nothing" do
    refute as(:carol).post?(posts(:alice_followers))
  end

  test "following is one way: carol does not follow alice back" do
    assert as(:alice).post?(posts(:carol_followers))
    refute as(:carol).post?(posts(:alice_followers))
  end

  test "a signed-out visitor sees public posts and nothing else" do
    assert signed_out.post?(posts(:alice_public))
    refute signed_out.post?(posts(:alice_followers))
  end

  test "everyone signed in sees a public post, follower or not" do
    assert as(:dave).post?(posts(:alice_public))
    assert as(:carol).post?(posts(:alice_public))
  end

  test "a nil post is never visible" do
    refute as(:alice).post?(nil)
    refute signed_out.post?(nil)
  end

  # --- Drafts ---------------------------------------------------------------
  #
  # A draft is a post with no published_at, and it is the one case where the
  # audience says nothing at all: until it is published it belongs to its
  # author alone, public or not.

  test "a draft is visible to its author and to nobody else" do
    assert as(:alice).post?(posts(:alice_draft))
    refute as(:bob).post?(posts(:alice_draft)), "bob's accepted follow is not a key to what alice hasn't posted"
    refute as(:dave).post?(posts(:alice_draft))
    refute signed_out.post?(posts(:alice_draft))
  end

  test "a public draft is not public until it is published" do
    refute signed_out.post?(posts(:alice_public_draft))
    refute as(:dave).post?(posts(:alice_public_draft))
    assert as(:alice).post?(posts(:alice_public_draft))
  end

  test "publishing hands the draft to the audience it named all along" do
    posts(:alice_public_draft).publish!
    posts(:alice_draft).publish!

    assert signed_out.post?(posts(:alice_public_draft))
    assert as(:bob).post?(posts(:alice_draft))
    refute as(:dave).post?(posts(:alice_draft))
  end

  test "a draft is not something a moderator can reach either" do
    refute Visibility.new(actors(:mo)).post?(posts(:alice_public_draft))
  end

  test "revoking a follow revokes the posts with it" do
    assert as(:bob).post?(posts(:alice_followers))

    follows(:bob_follows_alice).reject!

    refute Visibility.new(actors(:bob).reload).post?(posts(:alice_followers))
  end

  # --- A role is not a key --------------------------------------------------

  # Roles live in Authority, and Authority is allowed to consult Visibility.
  # Never the other way round. mo and ada hold the two highest ranks below the
  # owner and follow nobody at all, so if a role ever leaks into this object
  # they are the ones it will show something to.
  test "a moderator sees no more than a stranger does" do
    assert_staff_see_only_public actors(:mo)
  end

  test "an admin sees no more than a stranger does" do
    assert_staff_see_only_public actors(:ada)
  end

  # --- visible_posts must agree with post?, always --------------------------

  test "visible_posts agrees with post? for every actor and every post" do
    ([ nil ] + Actor.all.to_a).each do |viewer|
      policy = Visibility.new(viewer)
      queried = policy.visible_posts.pluck(:id).to_set

      Post.find_each do |post|
        assert_equal policy.post?(post), queried.include?(post.id),
          "visible_posts and post? disagree about #{post.title.inspect} for #{viewer&.handle || "a signed-out visitor"}"
      end
    end
  end

  test "visible_posts for a follower is their own posts plus those they follow, plus anything public" do
    assert_equal [ posts(:alice_followers), posts(:alice_public), posts(:alice_draft), posts(:alice_public_draft),
                   posts(:bob_followers), posts(:carol_followers) ].map(&:id).sort,
                 as(:alice).visible_posts.pluck(:id).sort
  end

  test "visible_posts carries your own drafts and nobody else's" do
    assert_includes as(:alice).visible_posts.pluck(:id), posts(:alice_draft).id
    refute_includes as(:alice).visible_posts.pluck(:id), posts(:carol_draft).id,
      "alice follows carol, which is not an invitation to read what carol hasn't posted"
  end

  test "visible_posts for someone who follows nobody is their own plus public" do
    assert_equal [ posts(:alice_public), posts(:dave_followers) ].map(&:id).sort,
                 as(:dave).visible_posts.pluck(:id).sort
  end

  test "visible_posts signed out is public only" do
    assert_equal [ posts(:alice_public).id ], signed_out.visible_posts.pluck(:id)
  end

  test "visible_posts narrows a scope rather than replacing it" do
    assert_equal [ posts(:bob_followers).id ], as(:alice).visible_posts(Post.by(actors(:bob))).pluck(:id)
  end

  # --- Profile links -------------------------------------------------------

  test "you can always link to yourself" do
    assert as(:carol).profile_link?(actors(:carol))
  end

  test "a member discoverable by every member is always linked" do
    assert as(:dave).profile_link?(actors(:bob))
    assert as(:carol).profile_link?(actors(:bob))
  end

  test "a connections-only member is linked to their connections" do
    assert as(:bob).profile_link?(actors(:alice))
  end

  test "a connections-only member is not linked to a stranger" do
    refute as(:carol).profile_link?(actors(:alice))
    refute as(:dave).profile_link?(actors(:alice))
  end

  test "following someone one way does not earn you their profile link" do
    assert actors(:alice).follows?(actors(:carol))
    refute as(:alice).profile_link?(actors(:carol))
  end

  test "an invisible member is linked only to their connections" do
    refute as(:alice).profile_link?(actors(:carol))
    refute as(:bob).profile_link?(actors(:carol))
  end

  test "an invisible member who becomes connected is linked" do
    Follow.between(actors(:carol), actors(:alice)).first_or_create!(follower_actor: actors(:carol), followed_actor: actors(:alice)).accept!

    assert Visibility.new(actors(:alice).reload).profile_link?(actors(:carol))
  end

  test "a signed-out visitor gets a profile link only to someone who chose the web" do
    assert signed_out.profile_link?(actors(:erin))

    refute signed_out.profile_link?(actors(:bob))
    refute signed_out.profile_link?(actors(:alice))
    refute signed_out.profile_link?(actors(:carol))
  end

  test "an internet member is linked to every member too, like a discoverable one" do
    assert as(:carol).profile_link?(actors(:erin))
    assert as(:dave).profile_link?(actors(:erin))
  end

  test "a nil actor is never linked" do
    refute as(:alice).profile_link?(nil)
  end

  # --- Profile pages -------------------------------------------------------

  test "a connections-only profile page is open to any member, unlike its link" do
    refute as(:dave).profile_link?(actors(:alice))
    assert as(:dave).profile?(actors(:alice))
  end

  test "an invisible profile page is for connections only" do
    refute as(:alice).profile?(actors(:carol))
    assert as(:carol).profile?(actors(:carol))
  end

  test "signed-out visitors have no profile pages, except the ones opted onto the web" do
    assert signed_out.profile?(actors(:erin))

    refute signed_out.profile?(actors(:bob))
    refute signed_out.profile?(actors(:alice))
    refute signed_out.profile?(actors(:carol))
  end

  # --- profile? and profile_link? must agree, always ------------------------

  # A link to a page the same viewer would be 404ed from is a disclosure: the
  # link says the page is there, the page says it is not. These two are edited
  # separately and drift the way the feed and the permalink would.
  test "nobody is ever shown a link to a profile they may not open" do
    ([ nil ] + Actor.all.to_a).each do |viewer|
      policy = Visibility.new(viewer)

      Actor.find_each do |actor|
        next unless policy.profile_link?(actor)

        assert policy.profile?(actor),
          "#{viewer&.handle || "a signed-out visitor"} is offered a link to @#{actor.handle}'s profile but may not open it"
      end
    end
  end

  # --- Comments ------------------------------------------------------------

  test "a comment is invisible when its post is" do
    refute as(:dave).comment?(comments(:bob_on_alice_followers))
    refute signed_out.comment?(comments(:bob_on_alice_followers))
  end

  test "a comment is visible when its post is" do
    assert as(:bob).comment?(comments(:bob_on_alice_followers))
    assert as(:alice).comment?(comments(:bob_on_alice_followers))
  end

  test "an invisible member's comment is hidden even on a post you can see" do
    assert as(:bob).post?(posts(:alice_followers))
    refute as(:bob).comment?(comments(:carol_on_alice_followers))
  end

  test "an invisible member's comment is hidden even on a public post" do
    assert signed_out.post?(posts(:alice_public))
    refute signed_out.comment?(comments(:carol_on_alice_public))
    refute as(:dave).comment?(comments(:carol_on_alice_public))
  end

  test "an invisible member sees their own comments" do
    assert as(:carol).comment?(comments(:carol_on_alice_public))
  end

  # Bob, not Alice: Alice wrote the post these comments are on, and an author
  # sees every comment on their own post whoever wrote it.
  test "an invisible member's connections see their comments" do
    Follow.create!(follower_actor: actors(:bob), followed_actor: actors(:carol)).accept!
    Follow.create!(follower_actor: actors(:carol), followed_actor: actors(:bob)).accept!

    assert Visibility.new(actors(:bob).reload).comment?(comments(:carol_on_alice_followers))
  end

  test "following an invisible member one way is not enough" do
    Follow.create!(follower_actor: actors(:bob), followed_actor: actors(:carol)).accept!

    refute Visibility.new(actors(:bob).reload).comment?(comments(:carol_on_alice_followers))
  end

  test "an author sees every comment on their own post, an invisible stranger's included" do
    refute actors(:alice).connected_to?(actors(:carol))

    assert as(:alice).comment?(comments(:carol_on_alice_followers))
    assert as(:alice).comment?(comments(:carol_on_alice_public))
    assert_includes as(:alice).visible_comments(posts(:alice_public)), comments(:carol_on_alice_public)
  end

  test "the author's view of a comment does not pass to the author's friends" do
    assert actors(:bob).connected_to?(actors(:alice))

    refute as(:bob).comment?(comments(:carol_on_alice_public))
    assert_not_includes as(:bob).visible_comments(posts(:alice_public)), comments(:carol_on_alice_public)
  end

  test "visible_comments agrees with comment? for every actor and every comment" do
    ([ nil ] + Actor.all.to_a).each do |viewer|
      policy = Visibility.new(viewer)

      Post.find_each do |post|
        queried = policy.visible_comments(post).pluck(:id).to_set

        post.comments.each do |comment|
          assert_equal policy.comment?(comment), queried.include?(comment.id),
            "visible_comments and comment? disagree about comment #{comment.id} for #{viewer&.handle || "a signed-out visitor"}"
        end
      end
    end
  end

  test "visible_comments on an invisible post is empty" do
    assert_empty as(:dave).visible_comments(posts(:alice_followers))
  end

  test "a nil comment is never visible" do
    refute as(:alice).comment?(nil)
  end

  # --- Media ---------------------------------------------------------------

  test "a photo is exactly as private as its post" do
    attachment = embed_photo(posts(:alice_followers))

    assert as(:alice).attachment?(attachment)
    assert as(:bob).attachment?(attachment)
    refute as(:dave).attachment?(attachment)
    refute signed_out.attachment?(attachment)
  end

  test "a photo on a public post is visible to anyone" do
    assert signed_out.attachment?(embed_photo(posts(:alice_public)))
  end

  test "an avatar is visible to any member but not to a signed-out visitor" do
    actors(:carol).avatar.attach(io: file_fixture("portrait.jpg").open, filename: "portrait.jpg", content_type: "image/jpeg")
    attachment = actors(:carol).avatar.attachment

    assert as(:dave).attachment?(attachment)
    refute signed_out.attachment?(attachment)
  end

  test "an attachment on anything else is refused" do
    refute as(:alice).attachment?(nil)
  end

  private
    def assert_staff_see_only_public(staff)
      public_ids = Post.publicly_visible.pluck(:id).sort
      assert_equal public_ids, Visibility.new(staff).visible_posts.pluck(:id).sort,
        "#{staff.handle} follows nobody: a role must not widen the feed"

      Post.all.each do |post|
        assert_equal post.audience_public? && post.published?, Visibility.new(staff).post?(post),
          "#{staff.handle} was told about #{post.title || post.id} by their role"
      end
    end

    def as(fixture_name)
      Visibility.new(actors(fixture_name))
    end

    def signed_out
      Visibility.new(nil)
    end
end
