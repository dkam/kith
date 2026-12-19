# Who is here, and how the door stands: counts, never people.
#
# The admin page and `kith:invites` both read the door, the cap and the member
# count from here, so the two cannot come to disagree about them. The rake
# task goes on to name everyone's allowance, because the console is the
# operator's; the page never names anybody. A role never widens Visibility,
# and a page that said who joined when, or who does what, would be exactly
# that.
class Instance::Census
  attr_reader :instance

  def initialize(instance = Instance.current)
    @instance = instance
  end

  # "Open.", or which of the two hard limits closed it, worded as
  # Instance#closed_because words it for the invites page.
  def door = instance.closed_because || "Open."

  # Members only. Readers will be their own line when the reader rank
  # exists, and will not count against the cap: see "Readers who are not
  # members" in docs/federation.md.
  def members = @members ||= Member.count

  # "12", or "12 of 40" under a cap.
  def members_against_cap = [ members, instance.member_cap ].compact.join(" of ")

  # Every rank, highest first, with the empty ones left in: "no moderators" is
  # an answer too.
  def members_by_rank
    counts = Member.group(:role).count

    Member.roles.keys.sort_by { -Member.rank_of(it) }.index_with { counts.fetch(it, 0) }
  end

  # Unclaimed and unexpired: the invites that a closed door or a full cap
  # would stop.
  def open_invites = Invite.open.count
end
