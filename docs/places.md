# Places and checkins

Notes from a design conversation on 2026-12-06, checked against `CLAUDE.md`,
`phase-two.md` and `federation.md` the same day. The conversation began from
an outside proposal: Foursquare-style recommendations that reach friends of
friends, with trust that weakens at each hop and only totals crossing between
instances. That proposal had not seen `CLAUDE.md`.

**This is not a licence to build any of it**, any more than `phase-two.md`
was. Where this document and `CLAUDE.md` disagree, `CLAUDE.md` wins. Items are
marked **Decided**, **Proposed**, **Open** or **Rejected**. Where the proposal
disagreed with the repo, the repo's rule is kept and the disagreement is marked
**Open**.

---

## Foursquare's checkin, not Swarm's

dkam, 2026-12-06: *"I loved foursquare and its checkin, and hated Swarm and
its privacy invasions."*

- **Decided (from `phase-two.md`): a checkin is a decision.** The member taps.
  Nothing is inferred: no background location, no "you seem to be at…"
  prompt, no neighbourhood sharing. Swarm launched in May 2014 with background
  location on by default and neighbourhood sharing, which put a member on
  their friends' map without a tap. That is the line `phase-two.md` already
  draws: *a checkin is a decision; a trace is surveillance.*
- **Decided (from `phase-two.md`): followers-only by default, even where the
  member's posts are public.** A post says where somebody was; a checkin says
  where they are now. Foursquare had its own hole here: in 2012, Girls Around
  Me put strangers' public checkins on a map, with their photographs.
- **Decided (from `phase-two.md`): a checkin can be `private`**, kept as a
  record and shown to nobody. That needs the `private` value on `Audience`
  that `phase-two.md` already asks for. A draft is the wrong tool for it.
- **Proposed: a delay, chosen at the tap.** Now, in an hour, or tomorrow.
  Followers see it then, and `occurred_at` keeps the real time. Kith cannot
  offer "when I've left" without knowing when somebody left, which is
  tracking.
- **Proposed: friends' checkins get their own page, not the feed.** The feed
  is guarded for posts (`phase-two.md`, *Prominence belongs to the kind*).
  Foursquare's friends list, sorted by most recent, was the thing people
  opened the app for, and it is a page you visit rather than one that
  interrupts you.

## Capture is the product

The outside proposal's best point: if logging is a chore, nothing else here
matters. A Foursquare checkin took two seconds.

- **Proposed: one tap from a list of nearby places.** The phone reads its
  location when the checkin screen opens, and at no other time.
- **Proposed: a checkin stores the place, not the phone's coordinates.** The
  position used to find nearby places is used once and dropped. Where a cafe
  is, is a public fact about the cafe; where the phone was, is not, and
  nothing needs it once the place is chosen.
- **Proposed: no star ratings.** Going back is the signal, and the checkins
  already record it. Stars are cheap to fake and mean different things to
  different people.
- **Proposed: tips.** A tip is a sentence somebody chose to write about a
  place, so it is *written*, not emitted (`phase-two.md`'s line), and it
  follows a post's rules: its audience is fixed when it is published, and it
  can be deleted.
- **Open: is a tip a post with a place attached, which reaches followers'
  feeds, or its own kind, which lives on the place's page?** Foursquare's
  tips lived on the venue page and interrupted nobody.

### Swarm history

- **Proposed: import a member's Swarm history, the way the Strava export
  arrives.** It's the member's own data download, held in a `swarm_export`
  source, and the next import is idempotent on Swarm's checkin id. Years of
  checkins means repeat visits from the first day, which no amount of tapping
  provides.
- Swarm's venue ids are Foursquare's place ids: Foursquare's own API
  documentation describes `fsq_place_id` as *"formerly known as Venue ID"*.
  So imported history lands on the same places as the open dataset below.
- **Open: what the download contains**, and in what shape. Check before
  building. Kith reads it by allowlist, as it reads a Strava export, and takes
  the venue, the time and the checkin's own text, never anything about other
  people.
- **Open: whether imported history can be shared, and how.** A decade of
  checkins is not something anybody will publish one by one. If friends are
  ever to see it, that is one decision for the whole import, made once.
- **Open: whether the import requires two-factor sign-in.** `phase-two.md`
  asks for it before a life log or a populated ride history goes live, and a
  decade of checkins is both.

## Places

- **Decided (from `phase-two.md`): a `Place` is the first shared noun.** Every
  other entry is personal; a cafe is the same cafe for everybody.
- **Proposed: a `places` table from the first checkin**, rather than freetext
  in `data`. `phase-two.md` called `data` first "not a wrong turning, only a
  smaller one", but adding ids to old checkins later is the expensive kind of
  migration: each one has to be matched by hand or by guesswork.
- **Proposed: `entries.place_id`, a real column**, not a key inside `data`. A
  place's page asks for checkins by place, and that wants an index.
- **Proposed: places keyed on Foursquare's open places id (`fsq_place_id`).**
  Three options were checked on 2026-12-06:
  - **Foursquare OS Places** is Apache 2.0, released monthly (the latest is
    2026-11-17), and its ids are the old venue ids, so Swarm history matches
    it. Since August 2025 each release comes with a delta file listing every
    place added, updated, removed or merged, and a merge names the id that
    survives. The catch: the dataset is now gated on Hugging Face. Getting
    it takes an account and agreeing that Foursquare may name your
    organisation in its marketing.
  - **Overture Maps** gives places stable ids (GERS ids, UUIDs since June
    2025), but a name change can change a place's id. A merge or split shows
    up as one id removed and another added, with nothing linking the two.
  - **OpenStreetMap ids** are not stable. A node becomes a way when somebody
    draws the building, and the id changes with it.
- **Open: is the Hugging Face gating acceptable?** If not, Overture is the
  fallback, and its ids do not match Swarm's.
- **Proposed: merges are applied from the monthly delta.** Checkins on a merged
  place move to the survivor, and the old row is deleted, because nothing is
  soft-deleted. A place the dataset removes keeps its row while any checkin
  points at it, because a cafe closing does not erase the visits.
- **Proposed: a place that isn't in the dataset belongs to the member who made
  it.** It has no `fsq_place_id`, it's never offered to anybody else as a
  place to check in, and its id never leaves the instance. A checkin there
  shows its audience a name, not a pin. Foursquare let anybody add a venue,
  and people's homes became venues that strangers could see.

## The nearby list, and who learns where you are

This is the hard part. The tap needs "places near here", which means sending
"here" somewhere.

- **Rejected: asking Foursquare's Places API on every tap.** Every checkin
  would tell Foursquare where a member is, and location data is Foursquare's
  business now: its product list includes a Movement SDK and audience and
  attribution products. That is Swarm again, by the back door.
- **Proposed: the instance keeps its own copy of the places in its region**,
  refreshed monthly from the delta, and the phone asks its own Kith. The
  location then goes no further than the server that already holds the
  member's checkins.
  - The SQLite that the `sqlite3` gem ships (3.54.1 in sqlite3 2.10.2, checked
    2026-12-06) is built without R*Tree; FTS5 is the only extension in it. A
    region's places are few enough for a bounding box over indexed latitude
    and longitude, or a column holding a grid cell, which needs nothing
    compiled in.
  - The dataset is Parquet, and nothing in the bundle reads Parquet. The
    extract is either made by a tool outside the app (DuckDB's command line,
    say), producing a file Kith imports, or read by a gem, and a gem means
    asking first.
- **Open: what a region is, and who picks it.** Probably the console, like the
  door and the cap.
- **Open: travel.** Outside the region the instance has no places, and travel
  is when Foursquare was most useful. The choices so far: fetch another area
  on demand, so the source learns an area rather than a point (if the data can
  be fetched by area at all); type a name, which makes a member's own place;
  or use the phone's own map search, which tells the phone's maker.

## What leaves, and to whom

- **Decided (from `CLAUDE.md`): being on the same instance grants nothing.**
  `Visibility` answers per follow. The proposal's *"inside your own instance
  you can see who went where"* is not how Kith works, and is not adopted.
- **Decided (from `phase-two.md`): location goes out through one sharing
  gate**, an object beside `Visibility` that every outward path asks. A
  checkin is a location, so the gate is built before checkins are, not after.
- **Proposed: a place's page shows what the viewer can already see.** Checkins
  and tips from people they follow and are allowed to see, and counts derived
  from that set and nothing wider, because counts are disclosures too.
  "Bob has been here twelve times" appears only to someone who can see Bob's
  checkins.
- **Proposed: federation carries friends' checkins the way it carries posts.**
  A follower's instance fetches them as that follower and keeps the words
  (`federation.md`, *The promise, said exactly*). The shared place id puts a
  friend on another Kith on the same page. That is the hop Kith already
  allows: a person you follow.
- **Open: MCP.** An agent's reading goes to a model provider, which is why a
  ride reaches an agent trimmed (`phase-two.md`, *Fitness*). Whether checkins
  reach an agent at all is the sharing gate's question.
- **Open (from `phase-two.md`): public checkins** leaving for another service,
  through `leaves_the_instance?`, the same rule posts obey.

## Friends of friends

The heart of the outside proposal, recorded here with the problems found in
it:

- Coverage comes from extra hops, weighted down each time: 1.0 for a friend,
  0.3 for a friend's friend, 0.1 at three hops.
- Instances publish totals, never rows, such as *"5 members visited 3+ times
  this quarter"*, with nothing below a minimum count of three, and some
  random noise.
- Instances follow each other. Each instance has a trust score, and a curator
  can lower it.
- People are weighted by how far their taste matches yours.

Its defence against fake reviews is sound, and Kith already has it: fake
accounts can link to each other endlessly but rarely into a real network, and
on Kith every account was invited by somebody.

**Open: whether to build any of it.** dkam has not decided. Against it:

1. **It breaks *"counts are disclosures too"*.** Every count in Kith is derived
   from what the viewer can already see. A two-hop total is made of exactly
   what they can't, sent to an audience nobody chose. If it is ever built, a
   member's checkins are counted only if they opt in, and the default is
   off.
2. **It disagrees with itself.** Hop weights depend on who is looking, but
   the totals are published per instance, which cannot know how far each
   visitor is from you without saying who the visitors are. Taste matching
   needs each person's visits to cross instances, which "only totals travel"
   forbids. A mayor across two hops names one person.
3. **A minimum count of three is weak at forty people.** "Three members went
   three times" to a suburban cafe says some of them live near it: repeat
   visits locate a home, which is the same reason rides are trimmed. A
   quarterly figure that goes from three to four says somebody new started
   going. At counts this small, noise either swamps the number or protects
   nobody.
4. **There is no instance-to-instance relationship to hang it on.** In
   `federation.md` people follow people. A curator would be a power held on
   somebody else's instance. Blocking an instance is moderation; weighting
   one is new machinery.

What keeps the option open costs nothing: the shared place id. Nothing else
needs building for it now.

## Mayorships

- **Decided (from `phase-two.md`): rejected on sight**, with streaks, karma,
  flair and leaderboards.
- **Open:** dkam loved Foursquare, and the mayor was part of it. One version
  stays within what the viewer can see: *the regular*, the most frequent
  visitor among the people the viewer follows, so each viewer sees their own.
  It shows nothing new. It is still a leaderboard of one, and that is what
  the rule was written about.
- **Rejected: a mayor across two hops.** It would show one person's name, and
  the place they go most often, to people they have never met.

## Taste matching

**Open, and the repo's rule stands until it is settled.** `phase-two.md` ranks
kinds once, globally, with "no per-viewer opinion". A match score is exactly
that, and computing it needs each person's visits to cross instances. It is
not adopted.

## Not doing

Background location, passive detection, neighbourhood sharing. Asking a
places API with a member's position. Storing the phone's coordinates beside a
checkin. Star ratings. Points and badges. Seeing checkins because you are on
the same instance. A two-hop mayor.

## Order

Nothing here comes before what `phase-two.md` already requires of location:
the `private` audience and the sharing gate. After that, roughly in order:

1. The `places` table on `fsq_place_id`, and a regional extract kept current
   from the monthly delta.
2. Checkins: one tap, followers-only or private, with the delay.
3. A page of friends' checkins, and each place's page, built from what the
   viewer can already see.
4. The Swarm import.
5. Tips.

With federation: friends' checkins from other Kiths. Friends of friends only
once the **Open** question above is decided, and only for members who opt in.

## Sources, checked 2026-12-06

- Foursquare OS Places, release list and terms:
  `huggingface.co/datasets/foursquare/fsq-os-places`, and the release notes
  at `docs.foursquare.com/data-products/docs/fsq-os-places-release-notes`.
- `fsq_place_id` "formerly known as Venue ID":
  `docs.foursquare.com/fsq-developers-places/reference/place-details`.
- Overture GERS ids and what changes them:
  `docs.overturemaps.org/gers/` and `docs.overturemaps.org/gers/stability/`.
- Swarm's launch defaults: TechCrunch, 2014-05-15, *"Foursquare's Swarm And
  The Rise Of The Invisible App"*; InformationWeek, 2014-08-26, *"Location
  Tracking: 6 Social App Settings To Check"*.
