# Kith

A private, invite-only network for a few dozen friends. Think "a private blog
with photos, plus a reader for your friends' private blogs".

It will **later** federate with other Kith instances (and read RSS / Mastodon),
so the schema must not assume everything is local — but **do not build
federation now**. Leave the seams; don't build the bridge. How it will
federate, and what has to be built before it, is designed in
`docs/federation.md`; that is a design, not a licence to build it.

The brief this was built from is kept verbatim in `docs/foundation.md`. This
file is the living version of it: where the two disagree, this one wins, and
*"Deviations from the original brief, and why"* below says what moved.

---

## Stack (fixed — do not substitute)

- Rails 8.1.x, Ruby 4.0.10, SQLite for **all** databases (primary, queue, cache,
  cable — separate files).
- `solid_queue`, `solid_cache`, `solid_cable`. Propshaft. Importmap.
  **No Node build step.**
- Tailwind via `tailwindcss-rails`. Hotwire (Turbo + Stimulus) used heavily:
  Turbo Frames/Streams for feed, comments and follow state. Minimal custom JS.
- Action Text for post bodies, with **Lexxy** as the editor — not Trix. Bodies
  are HTML, written in the editor and stored as written. There is no Markdown
  in the database; Lexxy's Markdown *shortcuts* are an input convenience.
- Auth from `bin/rails generate authentication`. **Not Devise.** Email/password
  is the way in, and stays the way in. Passkeys and OIDC come later, and both
  are things a signed-in member *adds* to an account that already exists — an
  identity provider must never be able to create a member, or invite-only means
  "plus whoever an IdP vouches for". See *"One password, and as many identity
  providers as you like"* in `docs/phase-two.md`. The one designed exception
  is a *reader*, who reads and comments but never posts or invites, created by
  an outside source such as Patreon on an instance whose owner connected it
  (*Readers who are not members* in `docs/federation.md`). Not built.
- **Two-factor sign-in with an authenticator app (TOTP)**, optional for
  everybody and **required for the life log**. Any member may turn it on from
  their settings; nobody else is made to. The arithmetic is RFC 6238 over
  Ruby's own OpenSSL in `Totp` — no `rotp` — and `ErrorReport`'s sibling rule
  applies: see *"The second factor"* below.
- Active Storage with `rails_storage_proxy` route resolution and
  `image_processing` (vips). Disk service in dev, S3-compatible in prod via env.
- Minitest, fixtures, system tests with headless Chrome. **No RSpec, no
  FactoryBot.**

### Gems

Beyond the Rails defaults, only:

- `image_processing` — Active Storage variants, EXIF stripping. With it,
  `ruby-vips`: image_processing 2 stopped requiring the processor itself and
  expects the app to name it. It was always in the bundle. `mini_magick` is
  not, because Kith processes with vips alone.
- `lexxy` — the Action Text editor (approved 2026-09-16, replacing
  `commonmarker` and Markdown storage).
- `mcp` — the official Ruby MCP SDK, behind each member's read-only agent
  endpoint (approved 2026-09-18).
- `rqrcode` — the QR code on the two-factor setup page (approved 2026-10-27).
  Pulls in `rqrcode_core` and `chunky_png`, both pure Ruby. It draws the SVG
  here, which is the point: the provisioning URI *is* the shared secret, so it
  must not be the `src` of an image nor travel to anybody else's renderer.
- `sentry-rails` — optional error reporting (approved 2026-09-16). Inert unless
  `SENTRY_DSN` is set; what may leave is `ErrorReport`'s decision. See
  *"Error reporting"* below.
- `rubyzip` — reads a Strava account export without extracting it (approved
  2026-10-26). FIT files are decoded by hand, in `Track::Fit`, not by a gem.
- `csv` — parses a Strava export's `activities.csv` (approved 2026-10-26). A
  bundled gem rather than a default one since Ruby 3.4, so under Bundler
  `require "csv"` raises LoadError unless it is named in the Gemfile.

**Ask before adding any other gem.**

---

## Product rules

These are design decisions, not suggestions.

- **Invite-only. No public signup.** An invite is single-use, expires, and
  records who issued it. Every member has an inviter except the first.
- **The first member claims the instance from the console.** While no member
  exists, every boot prints a setup code and `/setup` accepts it; the moment
  one member exists the code stops being printed and `/setup` returns 404.
  Being able to read the server's console is the only credential that exists
  before anybody has joined. The code is derived from `secret_key_base`, not
  stored, so every process agrees on it and it is never written down. See
  `Setup`. `rake kith:first_member` still works for a headless install, and
  `rake kith:setup_code` reprints the code.
- **Two limits on how Kith grows, and they are not the same question.**
  `members.invite_allowance` is the soft one: how many people any one member
  may bring in, so growth stays spread out. `instances.invites_open` and
  `instances.member_cap` are the hard ones, and either **overrides every
  allowance, an admin's and the owner's included** — otherwise "no more
  members" would only mean "no more members except the people who decide".
  A closed or full instance also **stops invites that are already out there**:
  if it did not, a cap would not be a cap. Set from the console — `kith:invites`
  reports, `kith:door`, `kith:member_cap` and `kith:allowance` change.
  An invite that expired unclaimed costs nothing against an allowance: it
  brought nobody in and now never will.
- **No reposting or boosting of any kind. No likes.** No algorithmic feed —
  strictly reverse-chronological.
- **Follows are directed.** `A follows B` is one edge with states
  `requested → accepted` (or `rejected`). Accepting **never** creates the
  reverse edge. A *connection* is derived: mutual accepted follows. The accept
  UI offers a one-tap "follow back", which creates a second, separate edge.
- **Post audience is fixed at publication and never changes**: `followers`
  (default) or `public`. Circles come later — leave room in the enum.
  Kith itself sends a followers-only post to no server but another Kith
  instance. What a member's own credential fetches, their MCP endpoint today,
  is theirs to answer for: they could have read it on the page. A draft's audience is still the author's to change — the promise is
  made to the reader when the post reaches them, not when it is begun.
- **A draft is a post with no `published_at`.** There is no status column: the
  timestamp is the whole fact, so nothing can be a draft and published at once,
  or published with no date on it. Publishing is an act (`Post#publish!`,
  `POST /posts/:id/publish`) and it happens once — an edit never re-dates a
  post, and there is no unpublishing, because the reader has already seen it.
  A draft is visible to its author **and to nobody else, whatever its audience
  says**, which `Visibility#post?` answers before it looks at the audience at
  all. It never fans out, so it never reaches a feed. This also leaves the seam
  for scheduling without building it: no date, a future date, a past date — the
  day that is wanted, `Post.live` becomes `where(published_at: ..Time.current)`
  and nothing else has to know.
- **Comments are flat.** No threading. Visible to the post's audience. A
  commenter's name is always shown; their profile link is rendered only if the
  viewer is connected to them **or** they are discoverable by `members` or
  `internet`.
- **Notifications pass the identical visibility check as the feed.** They are
  the classic side channel for leaks — route them through `Visibility` like
  everything else.
- **Nothing is soft-deleted.** Deleting a post deletes its media.
- **Member discoverability is one ladder of four rungs**, widest first:
  `internet` / `members` / `connections_only` / `invisible`, defaulting to
  `connections_only`. An invisible member's comments are shown only to their
  connections, and to the author of the post they are on: whoever writes
  under your post has written to you, and is not hidden from you, or from
  your notifications. There is deliberately **no second "profile visibility"
  setting**: who can find me and who can read my profile page are the same
  question asked at different distances, and two columns would mean two rules
  to keep in step with a truth table full of holes between them.
- **`internet` is the only rung the open web can see.** A signed-out visitor
  gets a profile page for an `internet` actor and a 404 for every other one —
  the same 404 a handle nobody has ever used returns. That page is a separate
  template (`profiles/anonymous`), not conditionals inside the members' one:
  avatar, name, handle, public posts, and nothing of the follow graph.
- **Readable and findable are different grants.** A public post's permalink is
  anonymously readable whatever its author's rung; it is *indexed* only when
  the author is on `internet`. The layout is `noindex, nofollow` everywhere
  else — see `ApplicationController#allow_indexing_by`, which both public
  surfaces ask, and which requires a signed-out viewer as well as the rung.
- **Opting onto the web is a one-way door**, so it is never the default. Once
  crawled, unpublishing is theatre.

### Strava export, and the trim

Phase two's first piece (kith-web#1, 2026-10-27). `docs/phase-two.md`,
*Fitness*, holds what is still to build — sharing, zones, the friends who see
a ride whole.

- **Strava arrives as an export, never through its API.** The API agreement
  lets data be shown only to the athlete it belongs to, which rules out the
  one thing Kith exists to do with a ride. A member's own export is their own
  file. So the `strava_export` source holds no credential: it is there so
  that `(source_id, external_id)` — the activity id — makes the next import
  idempotent. `StravaExport.new(member:, path:).import`, or
  `kith:strava_import` from the console.
- **Zip only, and running it again is how new rides arrive.** Exports are
  cumulative. A new id is a new draft; a known draft is rebuilt from the new
  row and file, and written only if something differs; a published workout
  is never touched; a draft whose id has gone from a cleanly parsed CSV is
  destroyed, track and all, and a published one stays, because a reader has
  seen it.
- **Read by allowlist.** `activities.csv`, and the `activities/` files its
  `Filename` column names — `\Aactivities/\d+\.(gpx|tcx|fit)(\.gz)?\z` and
  nothing else. Every other entry is never opened: an export is the whole
  account, with logins, messages, device ids, followers and privacy zones
  with street addresses in them. Nothing is extracted to disk, and every
  entry is capped at 64 MB *as it is read*, inner gzip included.
- **Fail closed.** Anything wrong with the CSV as a whole — a column missing
  or doubled, no rows, a blank, non-numeric or repeated id — refuses the
  import before anything is written. One bad activity is reported in
  `failed` as `[activity id, exception class]`, never a message, and gets no
  partial entry.
- **`data` is exactly** `name`, `activity_type` (Kith's own vocabulary,
  `Workout::ACTIVITY_TYPES`), `source_activity_type`, and Strava's own
  `distance_m`, `moving_time_s` and `elevation_gain_m`. Never the private
  note, weight, heart rate, calories, description, gear or weather.
  `Workout` refuses any other key.
- **The whole ride is kept, for its owner** (dkam: *"the only time to strip
  location is when sharing"*). `Workout#full_track` is every point, rounded to
  six places, as GeoJSON; the name is so that no view reaches for
  `workout.track` and renders the owner's copy to a reader. Nothing serves it
  yet: no route, no MCP tool, no coordinates in an error or the rake task's
  output. When something does, it goes through the media rules and
  `Visibility`. The original file is never kept.
- **No link out.** `uri` is NULL on every workout: the Strava activity shows
  the whole track and the true totals. The id is in `external_id`.
- **A member imports from settings** (kith-web#6), at `/settings/strava`. The
  zip arrives by direct upload, the way photos do, and the form carries only
  its blob's signed id — of a blob attached to nothing, because the job purges
  what it is given, and a photo's blob is not an export. A `StravaImport` is
  `queued → running → done | refused | failed`, one unfinished per member
  (the model checks; a partial unique index holds it). `StravaImportJob` is
  given the import's **id**, never a path, because a job's arguments sit in
  the queue database. It opens the blob as a tempfile, runs `StravaExport`,
  records the counts and failed ids, or a `Refused` message, or only the class
  of anything else, and **purges the zip in an `ensure`**. What it re-raises
  is `StravaImportJob::Failed`, carrying the class name and the backtrace and
  no cause, because the error report, solid_queue's failed executions and the
  job log all read the message. The result reaches the page by Turbo Stream,
  on a stream signed for that member alone. The zip is capped at 2 GB, on the
  blob, before anything is enqueued; `StravaExport` refuses more than 100,000
  entries from the zip's end record, before its directory is parsed.
- **`PurgeUnattachedBlobsJob` sweeps every hour**: any blob attached to
  nothing for a day goes — an export whose form never arrived, and the
  composer's orphaned photos alike — and an import left queued or running for
  a day is failed and its zip purged, so a dead process locks nobody out.
- **The stored track** is a GeoJSON Feature: a MultiLineString, one line per
  segment, with `properties.times` parallel to it in whole seconds **since
  that segment's first point** — never absolute, because on a trimmed copy an
  absolute time would time the cut, and a time is a distance. Elevation, or
  `times`, is left out of the whole track if any point lacks it.
- **A trim makes a gap, not a shortcut.** `Track#trim` drops every point
  inside a circle *anywhere* in the ride, ends a segment there, and drops any
  segment left with fewer than two points. Joining across would draw a line
  through the house.
- **The trim circle is off-centre, by an offset that never changes.** With a
  circle centred on home, the cut points of a few rides all sit on it and a
  circle fitted to them finds the front door (Hassan, Hussain and Bates,
  USENIX Security 2018); a random radius per ride does not help. So each
  circle is centred `members.trim_offset_m` metres along
  `members.trim_bearing_deg` from the point it protects, with radius
  R + offset, so nothing within R survives and the centre is not home. The
  offset is random per member, **stored** and `attr_readonly`, because a
  second offset is a second family of cut points; not derived from
  `secret_key_base`, because rotating that after a leak would quietly re-draw
  every one. It is in **metres, not a fraction of R**: with a fraction, a new
  radius slides the centre along the line from home, and two families of cut
  points then locate it exactly. In metres the circles are concentric, and
  fit no better together than apart — which also covers a Strava zone whose
  radius changes between imports.
- **What was cut must not be measurable.** The stronger attack (Dhondt, Le
  Pochat et al., CCS 2022) needs only the distance inside the circle, from
  the reported total against the visible track, or from timestamps. So a
  trimmed copy's figures will come from its trimmed track (`Track#distance_m`
  and friends), never from Strava's; only the owner sees Strava's.
- **The trim is pinned and versioned.** The formulas are in `Track::Geo` and
  `Track#trim`, and they are `Track::Trim::VERSION` 1: change one and it is a
  new version, never a fix. The shared copy will record its version. The
  fixtures in `test/fixtures/files/trim/` were answered by an independent
  Python implementation; do not edit one to make Ruby pass.


---

## Schema shape (federation-ready)

Integer primary keys. Don't reach for UUIDs.

- **`actors`** — `type` (STI: `LocalActor` / `RemoteActor` / `FeedActor`),
  `handle`, `domain` (NULL for local), `display_name`, `inbox_url`,
  `public_key`, `private_key` (local only, encrypted), `discoverable`.
  Everything that can author or be followed is an actor, local or not.
- **`members`** — credentials and email; `belongs_to :actor`. Local members
  always have an actor; remote actors never have a member. `role` is the
  ranked enum `member` / `moderator` / `admin` / `owner` — see `Authority` —
  `invite_allowance` is how many people they may bring in, and `time_zone` is
  where they read from (nullable: the instance's clock until they say).
  `trim_radius_m`, `trim_bearing_deg` and `trim_offset_m` are how their rides
  are trimmed when shared; the last two are random, set once and read-only.
  `otp_secret` (encrypted), `otp_enabled_at` and `otp_last_step` are the
  second factor — columns rather than rows because a member holds one
  authenticator, and 2FA is a condition on the one credential there is rather
  than a credential beside it. `two_factor?` is `otp_enabled_at.present?`, and
  there is deliberately no boolean next to the timestamp: two facts that can
  disagree is how "enabled, with no secret" happens. `otp_failed_attempts` is
  the wrong answers at the code page since the password was last given.
- **`posts`** — `belongs_to :actor`; `title` (optional), `audience` enum,
  `published_at` (**nullable: NULL is a draft**), `uri` (nullable now; will hold
  the post's stable URI when federation needs one, not an ActivityPub id), `remote` boolean. The body is **not** a column: `has_rich_text :body` puts it in
  `action_text_rich_texts`, and the post's photographs hang off that rich text
  as Active Storage embeds, in the places the author put them.
- **`follows`** — `follower_actor_id`, `followed_actor_id`, `state`,
  `accepted_at`. Unique on the pair.
- **`comments`** — `post_id`, `actor_id`, `body`.
- **`invites`** — `code`, `inviter_member_id`, `claimed_by_member_id`,
  `expires_at`.
- **`feed_items`** — `member_id`, `post_id`, `read_at`. Materialised per reader
  when a post is published (fan-out on write; it's forty people). This is the
  reader's unread state.
- **`notifications`** — `member_id`, `actor_id`, `subject` (polymorphic),
  `kind`, `read_at`.
- **`instances`** — one row, always (`Instance.current`): `invites_open`,
  `member_cap`. This Kith's own settings. The instance's name, description and
  its own actor will live here when federation needs them.
- **`mcp_tokens`** — `member_id`, `token`, `name`, `access` enum, `last_used_at`.
  The credential behind one of a member's MCP endpoints. A member holds as many
  as they like, named, because a reader on the phone and something that writes
  on the desktop are not the same grant. `access` is `read_only` or
  `read_write`, integer-backed and sparse so narrower grants fit between them,
  and it is **fixed at issue** — a token handed out as read-only never quietly
  becomes able to write. To change it, revoke and reissue.
- **`sources`** — `member_id`, `kind` (sparse enum: `strava_export`), `config`
  JSON, `last_imported_at`. A member's account on a service, one per kind.
  On members, because only local people hold accounts.
- **`entries`** — STI (`Workout`), `actor_id`, `occurred_at` (when it
  happened, not when it arrived), `published_at` (**NULL is a draft**, as for
  posts), `audience` (the same `Audience` concern as posts), `source_id` and
  `external_id` (unique together; a NULL source never collides), `uri`, and
  `data` JSON for the kind's own facts. The emitted record, as against the
  written one — see `docs/phase-two.md`, *The shape*.
- **`recovery_codes`** — `member_id`, `digest`, `used_at`. Ten per member, made
  at setup and shown exactly once. Sixteen base32 characters, stored as a plain
  SHA-256 digest: at eighty bits nobody chose there is no dictionary for
  bcrypt's cost to be slowing down, and ten are checked on every attempt.
  Spent rather than deleted, so "three left" is a question the table answers.
  Making new ones replaces every old one.

### Deviations from the original brief, and why

- `actors.discoverable` holds the enum. The brief listed the column on `actors`
  but described its values under "Member"; actors is the right home because
  remote actors need discoverability too, and a member's identity *is* its
  actor.
- `everyone` was renamed `members`, and `internet` added above it. The value
  had always meant "every member of this instance and nobody beyond it", which
  reads correctly only while there is nothing beyond the instance. With a rung
  above it, "everyone" is a word that means "not everyone" — and it is the rung
  people misread in the direction that hurts. The integer is still 0; the
  rename was code only.
- `notifications.kind` was added. `new_follower` and `follow_accepted` both
  point at a `Follow` subject and are otherwise indistinguishable.
- `posts.body`/`body_html` are gone. The brief assumed Markdown in, HTML out;
  the editor now produces HTML directly, so Action Text holds it and the two
  columns have nothing left to say. Photographs moved with it: they were a
  `has_many_attached :photos` tray under the post, and are now embedded in the
  body, which is why `Post#photos` reads `body.embeds_attachments`.
- `members.time_zone` was added. Nearly every time Kith shows is relative —
  "3 hours ago" is the same sentence in every zone — so this is for the few
  absolute ones, and for the day something is scheduled rather than posted.
  `ApplicationController` wraps the whole request in `Time.use_zone`, so no
  view has to remember to convert and no second path can forget. It is on
  `members` rather than `actors` for the same reason `role` is: it belongs to
  whoever holds the credentials, and a remote actor does no reading here.
- `members.role` was added, and is not in the brief at all. It is the smallest
  thing that answers "who may take a post down" without a roles table, a
  permissions table and a gem: one ranked integer, four values, and a policy
  object beside `Visibility` rather than a branch inside it.
- `instances` and `members.invite_allowance` were added. The brief said invites
  expire and are single-use but never said how many, which is fine until the
  day you want to stop. Two knobs rather than one because "slow down" and
  "we're full" are different sentences.
- `posts.published_at` became nullable, and that is how a draft is stored. The
  brief has no drafts in it. Two columns were considered and one was kept: a
  `status` enum beside the timestamp is a second fact that can disagree with
  the first, and the disagreement — published with no date, dated but a draft —
  is exactly the kind nobody notices. It is also not `created_at` under another
  name: a draft begun in March and posted in June belongs in June's feeds, and
  a federated or RSS post carries its origin's date rather than the moment we
  wrote the row.
- `feed_items.posted_at` was added, copied from the post. The feed is ordered by
  when something was *written*, not by when it was fanned out — otherwise
  back-filling an accepted follow drops old posts at the top of the reader's
  page.

---

## Media

- **Never expose an Active Storage blob URL in HTML.** Every image renders
  through `MediaController#show`, which takes an opaque attachment id (an
  Active Storage *signed id*), checks at request time that the current member is
  in the post's audience, and serves the file.
- Serve `Cache-Control: private, no-store` for non-public posts. Public posts'
  media may be cached.
- **Return 404, never 403, when unauthorised.** A 403 confirms the resource
  exists.
- Variants (`thumb`, `feed`, `full`) are generated and served through the same
  controller.
- Attachments get their **own** opaque signed id, from `AttachableMedia`.
  `ActiveStorage::Attachment#signed_id` is delegated to the blob, which
  identifies the *file* rather than the attachment hanging it off a particular
  post — and visibility is a property of the attachment.
- **Lexxy will hand out blob URLs unless you stop it, in two places.** It sends
  the URL it previewed each photo from back with the post, in the
  `<action-text-attachment url="...">` attribute; `Post#forget_attachment_urls`
  drops it before the body is stored, `MediaHelper#editable_body_html` puts a
  media URL back when the author reopens the editor, and `url` is left out of
  the Action Text sanitiser's allowlist so a stray one could never reach a
  reader anyway. It also previews a *freshly uploaded* photo, before any post
  owns it, from `data-blob-url-template` — which the composer points at
  `MediaController#pending`, a route that requires a session and stops
  answering the moment a post claims the photo.
- **`StripMetadataJob` rewrites the blob in place** rather than swapping in a
  new one. The body names each photograph by the blob's signed global id, so
  the blob has to keep its identity or the post renders with a hole in it.
- **Strip EXIF on upload, including GPS**, in two layers: every variant is
  re-encoded by vips with metadata stripped, and `StripMetadataJob` rewrites the
  original behind it (direct upload means the original is in storage before the
  form is submitted). Upright the image *before* stripping, or the rotation flag
  goes with everything else.
- `MediaHelper` is the only thing in the app that turns an attachment into a
  `src`. Keep it that way.
- **A direct upload needs a session.** Active Storage's controllers inherit
  from `ActionController::Base`, not `ApplicationController`, so they never
  ask who is there. Its direct upload let anybody make a blob and write into
  storage, with no cap on the size (kith-web#11). `DirectUploadsController`
  is drawn at the same path, ahead of it, with `Authentication`. Only that step
  is guarded: the `PUT` that carries the bytes is authorised by the token it
  hands out.

---

## Authorisation

A single policy object, `Visibility`, answers:

- can actor X see post P?
- can actor X see actor Y's profile link, or open their profile page?
- can actor X see comment C?

X may be **nil**. A signed-out visitor is not an error case to bounce at the
door; it is a viewer with less, and `Visibility` answers for it like any other.
`post?` says yes to a public post, `profile?` and `profile_link?` say yes only
on the `internet` rung, everything else is no. Media, notifications and the MCP
endpoint inherit that for free, because they were already routed through here.

It answers in two shapes — a predicate for one record (`post?`, `comment?`) and
a scope for many (`visible_posts`, `visible_comments`). The tests assert the two
can never diverge, by cross-checking every actor against every post and comment
in the fixture graph. That pair drifting apart is how a feed and a permalink
come to hold different opinions about the same post.

The same cross-check binds `profile_link?` to `profile?`: **nobody is ever
shown a link to a page they would be 404ed from.** A link that leads to a 404
is itself the disclosure — the link says the thing exists and the page denies
it — and the two methods are edited separately, which is exactly how they
drift.

**Every** feed, comment, notification, media and permalink query goes through
it. There is no second path. Cover it thoroughly with tests — this is the
privacy model, and a bug here is the whole product failing.

### Roles are a separate question, and `Authority` answers it

`Visibility` answers *"is this viewer in the audience?"* — a relation between
two people. `Authority` answers *"may this person act on the instance?"* — a
capability that comes from their role. They are two objects on purpose, because
of one rule:

**A role never widens `Visibility`.** An admin reads exactly the feed an
ordinary member reads. The dependency runs one way only: `Authority` asks
`Visibility`, and `Visibility` has never heard of a role. The moment
`Visibility#post?` grows an `|| admin?`, the privacy model is gone and nobody
notices for a year. `VisibilityTest` keeps two fixtures — `mo` and `ada` — who
hold rank and follow nobody, purely to assert they see no more than a stranger.

Which is also why **moderation is gated on seeing**: `Authority#delete_post?`
checks `visibility.post?` before it checks the rank, so a moderator may take
down a post that is already in front of them and nothing else. Moderation is
not a way *in*.

Four ranked roles on `members.role`, each carrying what the one below it
carries, with gaps in the integers for a rank we have not needed yet:

- **`member`** (0, default) — their own posts, comments, invites and settings.
- **`moderator`** (5) — + delete anyone's post or comment *that they can see*.
  Not edit: taking someone's words down is a power, rewriting them under their
  own name is not.
- **`admin`** (10) — + hand out roles below their own.
- **`owner`** (20) — + hand out admin. Whoever claimed the instance
  (`Member.create_first`). Kith can hold two owners; it cannot hold none, so
  the last owner cannot step down.

Ask `moderates?` / `administers?`, never `admin?` — a check written against one
exact role is a check that forgets everyone above it. Roles live on `members`,
not `actors`, because only local people have credentials: a remote actor holds
no rank here, ever.

There is no admin UI that changes anything. Roles are set from the console,
like the setup code: `kith:roles` lists them, `kith:role[email,moderator]`
changes one. The rake task goes around `Authority` deliberately — reading the
server's console is already the highest credential this instance has, and
`Authority` guards what members do to *each other* through the app.

What there is, is `/admin` (`AdminController`): read-only, for anyone who
`administers?`. It shows who is here and what the instance is carrying — the
door and the cap, members by rank, open invites, stored files, each database
file, the job queue — as **counts, never people**, because a page that named
who joins or posts would be a role widening `Visibility`. A moderator, a member
and a signed-out visitor get the routing 404, page and all, rather than a
redirect to sign in. The door, the cap and the member count come from
`Instance::Census`, which `kith:invites` reads too, so the two cannot disagree.

Two habits that fall out of it:

- **404, never 403**, for anything the viewer may not see — a post, a profile, a
  photo. A 403 confirms the thing exists. The tests assert that "hidden" and
  "does not exist" return the *same* status.
- **Counts are disclosures too.** A reply count, an unread badge: derive them
  from the visible set, not from the table.
- **`Cache-Control: public` only where there is no session.** The same URL
  renders a different body to a member — a follow button, their followers-only
  posts — and a shared cache knows nothing about anybody's session. Set it on
  the signed-out branch, never on a page rendered under a session.

A seam left for later: when federation lands, **an `invisible` member answers
nothing.** WebFinger and the actor document give the same 404 as a handle
nobody has used, and a follow request sent to them gets the same `202` as one
sent to nobody. That still works, because a follow request goes to the
*instance's* endpoint naming the handle and needs no actor document, and an
invisible member asking to follow someone introduces themselves in the request
rather than being looked up. (This replaces an earlier seam, under which the
actor document resolved for every rung: an anonymous lookup that answers is
the disclosure the 404 rule exists to prevent.) See *Finding someone* in
`docs/federation.md`. Don't build it now.

---

## Error reporting

Optional, and off unless `SENTRY_DSN` is set: no DSN, no client, no network.
The DSN points at a **Splat** instance — ours is `splat.apps.aapamilne.com` —
which speaks the Sentry protocol. Create a project there, press *Copy External
DSN*, and hand it to the container as `SENTRY_DSN`.

**A crash report is an export.** Kith is a private network, so this is the same
question `Visibility` answers, asked about a different reader, and it gets the
same treatment: one object decides, and there is no second path. That object is
`ErrorReport`, and every event goes through it via `before_send` and
`before_send_transaction`.

Four of Kith's URLs carry something that must not travel, and Sentry attaches
the URL to everything:

| | |
|---|---|
| `/join/:code` | a live invite — a credential, still spendable |
| `/passwords/:token/edit` | a password reset — a credential, still usable |
| `/media/:signed_id/:variant` | the permission to read one photograph |
| `/@:handle` | a person's name |

**The same strings arrive a second way, and this is the half that is easy to
miss:** `Referer` is in neither of sentry-ruby's PII denylists, so following a
link off `/join/<code>` carries that code out in the header of whatever breaks
next. `ErrorReport` scrubs both doors with the same rules. This is the media
rule wearing a different coat — an opaque id is only opaque until it is written
down somewhere else.

What is *kept* is deliberate too: the variant (`thumb`/`feed`/`full`) is not a
secret and says which size broke, and `/passwords/new` is the form rather than
a token, so blanking it would throw away which page failed for nothing.

`config.send_default_pii = false` does the rest — with it off, sentry-ruby 7
sends no request body, no cookies, no caller IP, no SQL bind values and no
query string. Breadcrumbs are limited to `:http_logger`; Kith's own logs carry
handles and titles. Tracing is off unless `SENTRY_TRACES_SAMPLE_RATE` is set.

**Structured logging is switched off, and this is not optional.** sentry-rails
7.0 turned it on by default and 7.1 turned it back off; Kith switches it off
itself either way, because a default is the gem's to change again. Its
`ActionController` subscriber attaches `path`
to *every* request rather than to failing ones — so a perfectly healthy GET of
`/join/<code>` would post that invite to Splat. Worse, a log event never passes
through `before_send`, so `ErrorReport` could not see it: errors were scrubbed
and the access log was not. `before_send_log` is wired to
`ErrorReport.scrub_log` anyway, because a switch and a hook that disagree is
how a later "let's just turn logs on" becomes a leak nobody looks for.

The one thing about a member that *is* sent is `ErrorReport.identity` — their
id, as an integer, and nothing else. "Is this one person or everybody?" is the
first question anybody asks about an error; a handle answers it no better and
names somebody in the process.

**Tests never report**, whatever the environment says — the initializer checks
`Rails.env.test?` as well as the DSN, because CI is exactly where a stray DSN
turns up. `ErrorReportingTest` boots a real second process to prove it, since a
boot with `SENTRY_DSN` set is a boot nothing else performs: the first version
of the initializer read an autoloaded constant and raised on exactly that boot,
with a green suite either side of it.

---

## The second factor

Optional for everybody, **required for the life log**, and never imposed on
anyone else. `Member#two_factor?` is the only question anything asks about it.

`Totp` is the arithmetic and nothing else — RFC 6238 over Ruby's own OpenSSL,
SHA-1, six digits, thirty-second steps, one step of drift either side, with
`Totp::Base32` for the few lines RFC 4648 needs that Ruby's standard library
does not have. It reads no column and writes nothing. `TotpTest` checks it
against the *published* vectors rather than against its own output, because an
implementation that agrees only with itself hands out codes no authenticator
app recognises and looks perfectly correct doing it.

**A code is spent once.** `verify` returns the *step* a correct code belonged
to, the caller stores it in `otp_last_step`, and a code at or before that step
is refused — so six digits read over a shoulder, or replayed from a form post,
are worth nothing the second time inside the thirty seconds they are otherwise
valid for. Confirming setup counts as a use, which is why
`enable_two_factor!` takes the confirming step and stores it. Spending is one
conditional `UPDATE` — the step moves only if it is still behind, a recovery
code is marked only if it is still unused — so two requests carrying the same
code at the same moment cannot both win.

**The pending step is not a session, and this is the whole point.** A correct
password from a member with 2FA on creates **no** `Session`. It leaves a
`generates_token_for :two_factor` token in the Rails session — five minutes, in
the encrypted cookie, nothing in the database — and
`TwoFactorSessionsController` is the only thing that reads it.
`require_authentication` looks at `cookies.signed[:session_id]` and nothing
else, so no page can open halfway through signing in. The token is keyed on the
password salt, the way Rails keys its own password-reset token, which buys a
rule for free: a password reset drops a pending token in flight, and a reset
ends with every session destroyed, so "forgot password" is not a way around the
second factor for whoever holds the mailbox.

**Wrong answers are counted in the database, never in the cookie.** Five, and
the password has to be given again. The Rails session is a cookie the browser
hands back, and it can hand back the same one every time — so a count kept
there reads zero forever for anybody who keeps the cookie the password step set
and sends it with each guess. The first version did exactly that. The count is
`members.otp_failed_attempts`, and the pending token is keyed on it as well as
on the salt: a wrong answer moves the count, which spends the token it came
with, and the code page issues the next one. A kept cookie is good for one
answer. Giving the password is what buys a fresh five, so `start_two_factor_for`
is the only place the count starts again.

**An unconfirmed secret belongs to the member it was shown to.** It waits in the
Rails session until a code confirms it, and the Rails session belongs to the
browser, not to whoever is signed in on it. So it is held beside the member's
id and offered to nobody else, and signing out resets the Rails session
outright. Both, because a session also ends from elsewhere — a password reset,
or 2FA turned on from another device — with nobody signing out on this browser.
Without them, whoever abandoned a setup with the QR code scanned would hold the
next person's second factor.

**Recovery is ten codes, and then the console.** They are shown exactly once,
rendered straight from the POST that made them so they never ride in a flash, a
cookie or a URL. Beyond them, `Member.disable_two_factor!` from the console —
deliberately not a self-service flow, because a "recover my account" path an
attacker can reach is a second door into what the first one was locked for.

**The QR code is the secret.** It is drawn here by `rqrcode` and inlined as
SVG, never an `<img src>`: the provisioning URI carries the shared secret, and
a URL ends up in access logs, `Referer` headers and a browser's history. That
is the media rule about blob URLs wearing a different coat. Every response from
`TwoFactorsController` is `Cache-Control: no-store` for the same reason, and
because the recovery codes are on one of them.

**Turning it off needs the password *and* a current code** — both, not either.
The password alone would let anybody at an unlocked browser take the second
factor off; a code alone would let them do it with a phone they had already
taken. That form and the one for new recovery codes are rate-limited **per
member**, not per address: the person guessing there already holds a session,
and the case worth worrying about is a stolen cookie, whose holder can change
their address and cannot change whose cookie it is.

---

## How to work

- **kith-web lives on GitHub, at `github.com/dkam/kith`, and it is public.**
  Issues, pull requests, review and commit messages are read by anyone, so
  nothing goes in one that could not go on the open web: no member, no
  instance's host name, no credential. Work goes up as a branch and a pull
  request there; CI runs on the pull request. `kith-web#N` in older commits
  and in this file is Gitea's numbering (`git.booko.info/kith/kith-web`,
  private, archived on 2026-12-03); GitHub's numbers are different, and each
  issue moved across says where it came from.
- Small commits, clear messages, one concern each.
- Tests for every model rule, exhaustive tests for `Visibility`, and system
  tests for the invite → post → follow → comment happy path.
- Views are plain Tailwind: quiet, text-first, generous whitespace, reader-like.
  **No component library.** Shared classes (`.field`, `.btn`, `.prose-kith`) are
  defined with `@apply` in `app/assets/tailwind/application.css` so the views
  stay readable.
- The look is the **Kith Design System**, imported 2026-09-16 and installed as
  the `kith-design` skill — read `.claude/skills/kith-design/readme.md` before
  designing anything new. Warm neutrals on paper (`--warm-50`), one accent
  (terracotta, permitted only on the unread dot, the one primary action on a
  screen, links in prose, and the focus ring), Literata for what a member
  wrote and Barlow for every control. Sentence case everywhere except the
  uppercase micro-labels (`.label`, `.micro`). **Do not add a second hue** —
  distinguish with whitespace, a hairline, or weight. Dark follows
  `prefers-color-scheme`, with `data-theme` on `<html>` as an override.
- A name is rendered by `shared/_actor_name`, the only place that decides
  whether a name is a link — and it asks `Visibility`.
- Use `bin/rails` generators where sensible; delete what they scaffold that we
  don't need.
- CI runs tests, system tests, brakeman, and rubocop-rails-omakase. Keep it
  green.

### Commands

```
bin/setup              # install, prepare databases, seed nothing
bin/dev                # Procfile.dev — server + tailwind watch + solid_queue
bin/rails test         # unit + integration
bin/rails test:system  # headless Chrome
bin/rubocop            # rails-omakase
bin/brakeman           # security scan
bin/rails kith:first_member[email,handle,name]
bin/rails kith:setup_code   # reprint the setup code, while nobody has joined
bin/rails kith:roles        # who holds which rank
bin/rails kith:role[email,moderator]   # member | moderator | admin | owner
bin/rails kith:invites      # the door, the cap, everyone's allowance
bin/rails kith:door[closed] # open | closed
bin/rails kith:member_cap[40]          # pass nothing to lift it
bin/rails kith:allowance[email,10]
bin/rails "kith:strava_import[email,/path/to/export.zip]"   # counts and ids only
bin/build              # build + push the image, and tag the release

# forgotten password — from bin/rails console, or bin/rails runner
Member.reset_password!("alice@example.com")   # => the new password; also signs them out

# lost the phone *and* the ten recovery codes. Also signs them out everywhere.
Member.disable_two_factor!("alice@example.com")   # or "@alice"
```

### Deploying

`compose.yml` is the deployment: a web container and a worker container, one
volume holding the four SQLite files and every photograph, and `.env` beside
it. Copy both to the host — **not** into a checkout you develop in, or
`./storage` is your development storage.

Two variables are required, and the container refuses to start without either.
`SECRET_KEY_BASE` is the obvious one. `KITH_HOST` is the address members reach
this Kith at: every link in an email is built from it and it is the only `Host`
header the app answers to, so a default would be a guess in both places —
Rails' generated `example.com` produces a password reset that arrives, looks
right and leads nowhere. One boot is exempt: `assets:precompile` runs in this
environment inside the image build, before any host exists, and Rails marks it
with `SECRET_KEY_BASE_DUMMY`.

Kith sends exactly one email — the password reset — through `SMTP_*`. Leave
them unset and that is the only thing that does not work; an invite is a link
you hand over yourself. Each is read for its **presence**, because compose
hands the container `SMTP_ADDRESS=` rather than nothing at all when `.env` is
quiet, and `ENV.fetch` takes an empty string for an answer: a relay at `""` on
port 0. The sender defaults to `kith@$KITH_HOST` rather than living in a second
place; `KITH_MAIL_FROM` overrides it for a relay that insists on its own
mailbox.

TLS is terminated by the proxy in front, so `assume_ssl` and `force_ssl` are
both on — without the first, Rails believes every request arrived unencrypted,
cookies are set without `secure` and a form POST can 422 on the CSRF origin
check. `/up` is excluded from the https redirect *and* from the host check,
because the health check is the container asking itself over http, by a name no
certificate covers.

**`AR_ENCRYPTION_*` stopped being optional on 2026-10-27.** Until two-factor
sign-in landed, exactly one column was encrypted — `LocalActor#private_key` —
and nothing ever wrote it, so an instance with those three variables unset
booted and ran perfectly. `members.otp_secret` is encrypted and *is* written,
the moment any member turns 2FA on. With the keys unset that write raises, so
set all three before anybody reaches that page. `compose.yml` says so too.

**The server must run NTP.** A TOTP code is derived from the clock, and Kith
allows one thirty-second step of drift either side. A server a couple of
minutes out rejects every correct code every member types, and the symptom is
"nobody can sign in" with nothing wrong in the logs.

`ProductionTest` boots a real production process to assert all of it, the way
`ErrorReportingTest` does. This is configuration the suite never otherwise
loads, so every line of it can be wrong for months with a green suite behind
it.

**A Strava export is up to 2 GB, and it passes through the proxy, Puma and
the worker's temp directory.** Production stores files with the Disk service,
so a direct upload is a PUT to `/rails/active_storage/disk/` on the web
container itself. The proxy in front must accept request bodies of
`StravaImport::MAX_BYTES` on that path, or a large export stops partway with
an error from the proxy rather than from Kith (nginx's default is 1 MB). Then
`StravaImportJob` reads it with `export.open`, which copies the whole zip into
the worker's temporary directory first: the worker needs that much free
space in `/tmp` for as long as an import runs.

### Releases

Several different things share the word *version*, and each has a name:

- **version** — which release this is. Hand-set SemVer in `config/version.rb`,
  survives a rebuild of identical code, names the image tag, goes in
  `CHANGELOG.md`, gets said out loud.
- **revision** — which commit the running container was built from. The
  Dockerfile writes it into a `VERSION` file from `ARG GIT_SHA`;
  `config/initializers/revision.rb` reads it at boot into
  `config.x.revision`, falling back to `git rev-parse` in **development only**
  — a deployed container has no business shelling out on boot. It is the only
  thing that answers "is what I just built actually running?" Both are shown
  at the foot of the settings page.
- **`McpServer::VERSION`** — the protocol surface's own version, which moves
  when the tools do, because it has clients on the other end of it.
- **`Kith::MINIMUM_NATIVE_VERSION`** — the oldest phone app this instance will
  talk to, published in its NodeInfo.

**Bumping `Kith::VERSION` on `main` is the release.** `main` lives on GitHub,
and its pipeline carries the release out:

- **`.github/workflows/build.yml` → `ghcr.io/dkam/kith`.** It runs by itself
  when a change to `config/version.rb` reaches `main`: amd64 and arm64 built
  natively and stitched into one manifest, tagged `:vX.Y.Z` and `:X.Y.Z`, and
  — for a non-pre-release — `:latest`, the git tag and a GitHub Release.

  **This is the image `compose.yml` deploys**, because this package is *public*:
  a host pulls it with no `docker login`, no token on disk and nothing to
  rotate.
- **`bin/build` → `git.booko.info/dkam/kith`** is the fallback, for a day
  GitHub cannot build. Run by hand, and the package is **private**. It reads
  the constant without booting Rails, pushes `:vX.Y.Z`, `:<sha>` and
  `:latest`, and then creates the git tag and pushes it to `origin` in the
  same run — *after* a successful push, because a tag for an image that does
  not exist is a lie. amd64 only, because that is what Kith is deployed to. A
  host that was never logged in to that registry fails the pull with
  *"repository does not exist or may require authorization"*, which reads like
  a build that never happened rather than a credential that was never
  supplied.

So a release is: bump the constant and push `main`. GitHub builds and moves
`:latest`, and the deployment follows on the next `docker compose up -d`. Pin
`image:` to `:vX.Y.Z` if a host should hold still. A pre-release (any version
containing a hyphen, e.g. `0.2.0-dev`) publishes its own image tag, moves no
`:latest`, and earns no git tag.

Gitea's registry also holds v0.3.0 and v0.4.0, copied byte for byte from
ghcr rather than rebuilt, from when kith-web lived on Gitea. A copy is one
command, if one is ever wanted again:
`docker buildx imagetools create ghcr.io/dkam/kith:vX.Y.Z -t git.booko.info/dkam/kith:vX.Y.Z`.

Tagging is not a separate step a human is trusted to remember, because they
don't: splat's `config/version.rb` once read 1.14.0 while its newest git tag
was v1.7.8 — eight releases with no commit you could check out.

---

## Phase 1 scope — build exactly this, then stop

1. App skeleton, `bin/setup`, `Procfile.dev`, CI.
2. Authentication, invites (issue, claim, expire), first member from the
   console setup code (and the rake task), profile settings (display name,
   avatar, discoverable, time zone).
3. Posts: create/edit/delete, drafts, title, rich text body written in Lexxy
   with photographs embedded in the prose (drag, paste or pick; direct upload),
   audience selector, permalink.
4. Follows: request, accept, reject, unfollow, follow back, with Turbo Stream
   button updates.
5. Reader: chronological feed of accepted-follows' posts plus own posts, unread
   markers, mark-read on scroll (Stimulus IntersectionObserver), paginated with
   Turbo Frames.
6. Flat comments with the gated profile-link rule.
7. Notifications: new follower, follow accepted, new comment on your post.
8. `MediaController` as specified.
9. MCP endpoints, added 2026-09-18 after the original eight. A member makes as
   many as they want from settings, each named and each either read-only or
   read-and-write, with copy, reset and revoke, and per-client instructions for
   Claude Code, opencode and Claude Desktop. The tools are `whoami`, `feed`,
   `post`, `notifications`, and — only on a read-and-write endpoint —
   `write_post`, `comment` and `mark_read`. A read-only endpoint is never told
   the writing tools exist; `McpServer.tools_for` decides once, from the grant.

**Not in phase 1**: federation, ActivityPub, RSS ingest, circles, likes,
passkeys, OIDC, search, DMs.

**Phase two began 2026-10-26** with the Strava export importer (kith-web#1):
sources, entries, `Workout` and `Track`. See *"Strava export, and the trim"*
above, and `docs/phase-two.md` for what is designed but not yet built.

---

## Things that will bite you

- **A direct upload is in storage before its form arrives.** Whatever the
  form then decides, the file is already there: so a size cap is checked on
  the blob, never on a field, a refused upload is purged on the spot, and
  `PurgeUnattachedBlobsJob` catches the uploads whose form never came. For a
  Strava export that file is the member's whole account.
- **Nothing about a Strava zip's contents may reach a log, an error report or
  a page** — not an exception's message, and not the blob's filename, which
  is Strava's. A refusal's message is shown only because it is a
  `StravaExport::Refused`, which names a part of the file and never a value
  from it; `StravaImport#refuse!` will take nothing else. `filename` is in
  `filter_parameters` for the direct upload's request line.
- **Strava's `activities.csv` repeats its headers.** Distance, Elapsed Time,
  Max Heart Rate, Relative Effort and Commute each appear twice: first in
  display units (Distance in km), then in SI (metres, seconds).
  `CSV.parse(headers: true)` hands back the first, which is wrong.
  `StravaExport` resolves columns by name, takes the last Distance, and
  refuses the import if Distance is not there exactly twice or any other
  column it reads is not there exactly once.
- **A real export's TCX has whitespace before `<?xml`**, which a strict
  parser refuses. `Track::Xml` strips it.
- **A GPX may hold a one-point segment; a MultiLineString may not.** `Track`
  joins a lone point to the next segment, or the one before if it is last,
  as it is built. Dropping it would lose where the ride may have begun, and
  move the trim's start circle; keeping it alone would write a track
  `Track.from_geojson` then refuses.
- **`full_track` is its owner's alone**, and the whole ride: it is a GPS trace
  of their house. Never render it, return it from MCP or an API, or print a
  coordinate from it. A reader will get the trimmed copy, which sharing adds.
- **Never print a name, a coordinate or a zone** from an import — not in a
  log, an exception message, the rake task's output, or a test's failure
  message. Activity ids only. An `assert_equal` on two tracks prints both.
- **Development runs the same four SQLite files as production**, and the same
  solid_queue / solid_cache / solid_cable stores. Jobs do not run unless
  something is working the queue: use `bin/dev`, not a bare `bin/rails server`,
  or posts will never reach anyone's feed.
- **Links inside a Turbo Frame navigate within the frame.** The feed's
  pagination frame sets `target="_top"` for exactly this reason; without it,
  clicking a post title renders the permalink inside the feed.
- **System tests hand the browser a session cookie** rather than driving the
  sign-in form (`sign_in_as`). `HappyPathTest` signs in through the real form
  once, with a password, from an invite — that is where form sign-in is covered.
  Driving it at the top of every scenario made the suite depend on headless
  Chrome reliably accepting keystrokes into a password field, which it does not:
  dropped keystrokes left `required` fields empty, HTML5 validation then blocked
  submission silently, and it looked like a sign-in that produced no request.
- **Selenium clicks by coordinate.** `ApplicationSystemTestCase#visit` waits for
  the stylesheet to apply before returning, because a late layout shift makes
  clicks miss.
- **Capybara 3.40 clears Chrome for the origin `*`, which Chrome 158 refuses**,
  and every system test then errors at teardown with *"\* is not a valid
  URL"* — after its own assertions have passed. `ApplicationSystemTestCase`
  swaps `*` for the app's origin rather than swallowing the error, because that
  call is the only thing clearing one test's session cookie before the next;
  `TestIsolationTest` fails if it ever stops doing so. Delete the patch once a
  Capybara release stops sending `*`.
- **Only ever run one test process against `storage/test.sqlite3` at a time.**
  A second one produces `SQLite3::BusyException` that surfaces as unrelated,
  baffling failures five seconds later.
- **A photo appears in the composer before its upload has finished.** Lexxy
  draws it from a local preview the moment it is chosen, and the signed id that
  names it in the post only arrives when the direct upload returns. Submitting
  in between posts the words without the photographs, silently, because the
  editor is showing them. `drop_photos` in the system tests waits for the
  `/media/pending/` URL, which is the first thing that proves the upload is
  done.
- **The MCP token is in the query string on purpose.** It is the only place a
  credential can ride that every MCP client accepts — the phone apps take a URL
  and nothing else — and `token` is already in `config.filter_parameters`, so
  the request line and the parameters come out `[FILTERED]`. What filtering
  does *not* cover is the SQL echo in development, which is why
  `McpController#authenticate_token` silences the logger around the lookup.
- **An agent hands us text, never markup.** `write_post` takes plain text and
  makes the paragraphs itself, escaping as it goes. Kith stores HTML because
  the editor produces HTML; nothing is gained by letting a JSON-RPC caller
  choose the markup that gets stored.
- **Name every two-factor field `otp_…`** — `otp_code`, `otp_recovery_code`.
  `:otp` is already in `config.filter_parameters`, and that prefix is the only
  reason a second factor does not get written into the log. Call one of them
  `code` and the filtering silently stops applying.
  `TwoFactorSessionsControllerTest` broadcasts the Rails logger into a StringIO
  through a whole sign-in and asserts the code, the recovery code and the
  secret are all absent — and that `[FILTERED]` is *present*, because a capture
  that logged no parameters at all would prove nothing.
- **The pending two-factor token is not a session.** Nothing behind
  `require_authentication` may open on it. It is a token in the Rails session,
  not a `Session` row, and `resume_session` has never heard of it — but the
  check that keeps it that way is one test, which walks four guarded pages
  holding a pending token and asserts all four bounce.
- **A password reset must not route around the second factor.**
  `PasswordsController#update` ends with `sessions.destroy_all`, so the next
  sign-in still asks for a code; and the pending token is keyed on the password
  salt, so a reset mid-flow drops a token already in flight. Both halves are
  tested, because either one alone would look like it worked.
- **The Rails session is a cookie, and a cookie can be sent back unchanged.**
  Anything kept there that a client gains by rewinding — an attempt count, a
  "used" flag — is not kept at all. Count in the database. The first two-factor
  sign-in counted wrong codes in the session; keeping one cookie made the count
  read zero forever, and the only test of it was a browser that politely sent
  back whatever it was last given.
- **Turbo Drive discards a 200 response to a form submission**, which is why
  the two-factor setup and new-codes forms carry `data-turbo="false"`. They
  *render* the recovery codes from the POST rather than redirecting, so ten
  live codes never ride in a flash, a cookie or a URL — and with Turbo in the
  way the submit button simply did nothing, with no error anywhere. The device
  consent form in `docs/api-v1.md` opts out for a related reason.
- **Lexxy's stylesheet is unlayered, and unlayered CSS beats every cascade
  layer** however specific the layered selector is. Overrides for it therefore
  sit outside `@layer components` in `app/assets/tailwind/application.css`;
  inside, they are silently ignored.
