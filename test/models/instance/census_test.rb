require "test_helper"

class Instance::CensusTest < ActiveSupport::TestCase
  setup { @census = Instance::Census.new(Instance.current) }

  test "the door is open, or says which limit closed it" do
    assert_equal "Open.", @census.door

    Instance.current.update!(invites_open: false)
    assert_equal "Invites are closed.", Instance::Census.new(Instance.current).door

    Instance.current.update!(invites_open: true, member_cap: Member.count)
    assert_equal Instance.current.closed_because, Instance::Census.new(Instance.current).door
  end

  test "members are counted against the cap only when there is one" do
    assert_equal Member.count.to_s, @census.members_against_cap

    Instance.current.update!(member_cap: 40)
    assert_equal "#{Member.count} of 40", Instance::Census.new(Instance.current).members_against_cap
  end

  test "every rank is listed, highest first, the empty ones too" do
    members(:mo).update!(role: :member)

    by_rank = @census.members_by_rank

    assert_equal %w[ owner admin moderator member ], by_rank.keys
    assert_equal 0, by_rank["moderator"]
    assert_equal Member.count, by_rank.values.sum
  end

  test "an outstanding invite is unclaimed and unexpired, whoever issued it" do
    members(:bob).issued_invites.create!
    members(:carol).issued_invites.create!(expires_at: 1.day.ago)

    # The `open` fixture, and bob's. Not the expired one, the claimed one, or carol's.
    assert_equal 2, @census.open_invites
  end
end
