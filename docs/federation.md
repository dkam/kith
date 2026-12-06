# Federation, and what it needs first

Notes from a design conversation on 2026-12-04, checked against `CLAUDE.md`
and `phase-two.md` on 2026-12-05.

**This is not a licence to build any of it**, any more than `phase-two.md`
was. Where this document and `CLAUDE.md` disagree, `CLAUDE.md` wins until the
disagreement is settled and moved there. Items are marked **Decided**,
**Proposed** or **Open**. Where the conversation's notes disagreed with the
repo, the repo's rule is kept and the disagreement is marked **Open**.

---

## The promise, said exactly

**Decided:** no ActivityPub and no AT Protocol. Kith uses plain, documented
web standards — JSON Feed, WebFinger and HTTP Message Signatures (RFC 9421) —
and borrows ActivityStreams' *vocabulary* where it already fits. Mastodon and
Bluesky following Kith is not planned for now (see *Interop*).

What makes Kith worth federating is that **an audience is enforced by the
instance that holds the post**. ActivityPub copies a followers-only post to
every follower's server and trusts each one to keep it there. Kith asks the
post's home instance every time, and the home instance asks `Visibility`.

The loose version, "a private post is only ever served from its home", is not
true. It is better to know where it bends:

- **Decided: words are copied; photographs are not.** A follower's instance
  fetches the feed as that follower and keeps what it was given, or there
  would be nothing to show in the reader. The words are stored as a remote
  post (`posts.remote` and `posts.uri` already exist). That is not a repost:
  it is the author's post, held for the members it was delivered to. The
  photographs in it are fetched by the reader's browser from the home
  instance every time, and never stored anywhere else (*Images*). Photographs
  carry faces, children and places, and they are large. A reader that showed
  nothing while the author's instance was down would be a bad reader.
- **What was fetched as a reader belongs to that reader.** If two members of
  one instance follow the same remote person, each sees what the home instance
  gave *them*. The follower's instance never works out an audience for itself
  from the follow graph. That would be ActivityPub's `to`/`cc` again, and it
  breaks the day circles exist. The record that something was delivered to a
  member is a `feed_items` row, which already exists and already means exactly
  that.
- **A copy must be told when it is no longer allowed.** After a delete, an
  unfollow, a block or a lapsed membership, the follower's instance must drop
  its copy (*Tombstones*).
- **Nothing that arrived from elsewhere is public here.** Today
  `Visibility#post?` says yes to any public post, which is right while every
  post is local. A remote or feed post marked public must not become readable
  by a signed-out visitor on this instance's domain: serving someone else's
  words under our domain is publishing them. That check has to ask
  `post.local?` before the first remote post exists.

The same rule (fetched as a reader, belongs to the reader) covers a
credentialed feed (*The reader*) and a member's own tokenised feed. It is one
rule, not three.

## Instances

- **Decided:** one multi-user instance per household or circle. Federation
  happens between instances. A remote actor is an `Actor` whose posts arrive
  by fetch, not by insert.
- **Decided:** separate contexts (personal, work) get separate instances, not
  separate actors on one instance. Identities that share an instance can be
  linked, and a host or payment provider that objects to one context takes
  down all of them.

## Who is asking: signed requests

- **Decided:** every instance-to-instance request is signed with RFC 9421,
  using **one Ed25519 key per instance** (`OpenSSL::PKey.generate_key("ED25519")`,
  no gem). Raw keys, no certificates: the key is fetched over HTTPS from the
  instance's domain, so it is exactly as trustworthy as that domain.
- **Decided:** the request names the actor it speaks for in a signed
  `Kith-Actor` header, and **an instance may only speak for actors on its own
  domain.** The instance holds every local actor's private key anyway, so
  per-actor transport keys would add rotation and fetching with no security
  gain.
- **Decided:** rotation from day one. Keys get a versioned `kid`
  (`https://kith.example/keys/instance#2026-12`) and are cached with a TTL. A
  failed verification triggers one refetch before rejecting, rate-limited per
  `kid` so that a stream of bad signatures cannot become a stream of fetches.
  There is a written procedure for a compromised key.
- **Proposed:** sign `@method`, `@target-uri`, `kith-actor` and, on anything
  with a body, `content-digest`, plus the `created` parameter. Refuse any
  signature more than a few minutes old.
- **The key lives on `instances`**, where `CLAUDE.md` already says the
  instance's own identity goes. Its private half uses Active Record
  encryption, as `LocalActor#private_key` does.

What keys are not for (**Decided**): not signing posts, because Kith does not
relay and a post fetched from its home over TLS is already proved. Not signing
URLs or feed tokens that the same instance both issues and checks: that is a
job for HMAC. Rule of thumb: an asymmetric key earns its place only when the
verifier is not the signer *and* the message passes through someone
untrusted. Federated image URLs are the one place that passes the test
(*Images*).

### `Visibility` with a remote viewer

A signed request makes a `RemoteActor` the viewer, and `Visibility.new(viewer)`
already takes an actor. But it was written when every viewer was a member, and
several answers assume it:

- `profile?` says yes to any signed-in viewer unless the subject is
  `invisible`, and `profile_link?` says yes on the `members` rung. `members`
  means *this instance and nobody beyond it*; `CLAUDE.md` renamed it from
  `everyone` for exactly that reason. So a remote viewer must get the
  signed-out answer there, widened only by a connection.
- `commenter_visible?` and `hidden_commenter_ids` make the same assumption.
- `attachment?` shows an avatar to anyone who is not signed out.

The rule: **a remote viewer is a stranger with a name.** It sees what a
signed-out visitor sees, plus whatever its own accepted follows and
connections grant. Add remote actors to the fixture graph that
`VisibilityTest`'s cross-check runs over before the first remote viewer
exists, not after.

## Finding someone, without confirming they exist

**This changes a seam in `CLAUDE.md`**, which says the actor document must
resolve for every local actor whatever their rung, so that a remote follow
request can reach an invisible member. But an anonymous lookup that resolves
is exactly the disclosure the 404 rule exists to prevent: anyone can ask
WebFinger whether `carol@kith.example` exists, and it answers yes.

- **A follow request does not need the actor document.** It is a signed POST
  to the *instance's* endpoint (found at a well-known URL on the domain)
  naming `acct:carol@kith.example`. If Carol exists, she sees a request. If
  she accepts, her instance replies with her actor document, keys and
  fingerprint. This replaces `actors.inbox_url` with one endpoint per
  instance, so `RemoteActor`'s validation and its comment ("another Kith or
  ActivityPub server") go too.
- **Decided: an `invisible` member answers nothing.** WebFinger and the actor
  document give the same 404 as for a handle nobody has used, and a follow
  request addressed to them gets the same `202` as one sent to nobody.
  Someone who already knows them can still ask; they learn nothing until the
  member answers. The cost is that a mistyped handle goes silently nowhere,
  which is acceptable on the one rung that means *nobody*.
- **Proposed: an invisible member introduces themselves; nobody looks them
  up.** An invisible member may ask to follow anyone, as they can today. Here,
  the person asked sees their avatar and name with no link, because
  `profile_link?` wants a connection, and accepting lets them read; it opens
  nothing in the other direction. Across instances the request carries the
  requester's signed actor document (name, avatar, key, fingerprint), so the
  instance asked never has to look them up, and *"answers nothing"* needs no
  exception. Follow back is a request to their instance's endpoint, which
  needs no lookup either. A pending request does not grant a look at their
  profile: it shows what a comment shows, and a connection shows the rest.
- **Proposed: every other rung answers a signed lookup**, and an anonymous
  lookup answers only for `internet`. Someone who types an exact handle
  already knows the person, so resolving it is not *finding* them in the
  ladder's sense.

**Decided:** WebFinger links to the actor document and does not carry keys
itself. The actor document carries the identity key as a JWK
(`{"kty":"OKP","crv":"Ed25519","x":…,"kid":…}`). The instance key is at a
well-known URL.

## Identity keys, one per actor

This is separate from the transport key and used **only** for rare statements
about identity: a move, a key rotation, an alias. It never signs requests.

- **Decided:** an Ed25519 key, generated when the actor is created. It fills
  the existing `actors.public_key` and `private_key` columns, which nothing
  writes yet; `LocalActor` already encrypts the private half. The migration
  that turns this on gives existing actors a key too. It is cheap now and
  expensive to retrofit once remote instances have recorded who everybody is.
- **Decided: where the private key lives, by threat.**
  1. *A leaked database or backup:* Active Record encryption, as now.
  2. *A dead server*, the most likely failure: a recovery kit the member can
     save (32 bytes, about 52 base32 characters, printable), and a copy inside
     their export, wrapped with a passphrase they choose at export time.
  3. *A hostile operator:* an optional "I'll hold it myself" mode. Once the
     member confirms they have saved the kit, the server deletes its copy and
     keeps only the public key. Opt-in, never the default.
- **Decided against:** emailing the key in any form. Email is permanent and
  searchable, a password-derived wrapping can be brute-forced offline, and
  Kith sends exactly one email by design.
- **Proposed:** the server-held copy is the default, and the kit is offered in
  settings rather than forced at signup. Signing up already means an invite, a
  password and possibly a second factor. For a family member, the realistic
  migration is the operator doing it for them.

### Identity is the key's fingerprint

- **Proposed:** an actor's stable identity is the fingerprint of its first
  identity key. Handles and WebFinger are the human layer on top. A
  `RemoteActor` records the fingerprint the first time it is seen. Build that
  with the very first remote actor, because it cannot be recovered afterwards.
  It is a column, not a primary key: keys stay integers.
- **Proposed:** each actor publishes a small signed log of key rotations and
  moves, each entry signed by the key before it. A verified move updates the
  `RemoteActor` row's location in place. This is not the merge `phase-two.md`
  forbids: *link, do not merge* is about two accounts somebody *believes*
  belong to one person, while a move signed by the key is the same identity,
  proved. `actor_links` remains for the first case.
- **Accepted cost:** lose every copy of the key and the identity cannot be
  recovered. The server copy and the kit are the mitigation.

### pkarr, for a domain that has died

- **Proposed, later:** a pkarr signed packet under the identity key, holding a
  `_kith` TXT record (`kith=https://new.example/@dkam`) and a sequence number.
  Followers who hold the fingerprint can then find the new home after the old
  domain is gone. Kith only builds and verifies packets and talks HTTP to
  relays; it needs no DHT client. Relays are configurable, several at once:
  public pkarr relays onto the Mainline DHT, n0's `dns.iroh.link` (ask n0
  before relying on it for records that aren't iroh's), or a self-hosted
  `iroh-dns-server`. Records verify themselves, so where they are stored does
  not affect trust. Anyone can republish a packet unchanged without the key.
- **A record is a disclosure.** Relay operators, and any DHT node that stores
  the record, can read a member's handle and home instance in the clear. So a
  record is published when the member moves, not in advance, and for a member
  below `members` on the ladder, only if they ask for it.

## Feeds, and telling a follower something changed

- **Decided (from `phase-two.md`):** an accepted `Follow` is the subscription.
  There is no subscriptions table.
- **Proposed:** Kith-to-Kith feeds are JSON Feed, fetched with a signed
  request, and contain exactly what `Visibility` lets that remote actor see.
- **Proposed:** a change is announced with a **signed "changed" POST**, and
  the follower's instance then fetches. This is not WebSub. WebSub delivers
  the content itself to a callback (a "fat ping") and secures it with a shared
  HMAC secret. A private WebSub would be a second channel for private posts
  and a second signing scheme alongside RFC 9421. A signed fetch keeps it to
  one path, with polling as the fallback. WebSub stays in mind for the public
  feed.
- **Proposed:** a **public feed** of public posts, only for actors on the
  `internet` rung. A feed URL that answered for anyone else would confirm a
  handle that the profile page 404s.
- **Proposed: tokenised feeds** for a member's own feed reader (NetNewsWire and
  the like, which cannot sign requests). The token is the member's own
  credential, revocable, and shaped like `mcp_tokens`. `CLAUDE.md`'s *"public
  posts are the only thing that will leave the instance"* is already untrue
  of MCP, and gets rewritten to the rule Kith actually keeps: **Kith itself
  sends private posts only to Kith instances; what a member's own credential
  fetches is theirs to answer for.**
- **Proposed: full text.** The token feed is the reader's own feed, served by
  their own instance, and its links go there. A feed reader keeps what it
  fetched, and a delete does not reach it: revoking a token stops the next
  fetch and nothing else. The alternative was a title and a link, which keeps
  the words at home. It was dropped because Kith already gives a member's
  credential the full text: MCP's `read_post` hands a followers-only body to
  whichever AI client the member connected. A feed reader is the same grant,
  and the same rule (*what a member's own credential fetches is theirs*)
  covers both. The page that issues a token says that a feed reader keeps
  what it was given.
- **Decided: no per-post switch** for where a post may be read (*"only on my
  home Kith"*). An audience is the one thing an author sets, and it means the
  same thing everywhere.
- **Rejected: blanking a deleted post in the feed**, so that readers replace
  what they hold with nothing. Some readers update an item in place, and
  Feedbin does, but it keeps the original and offers a diff against it, so
  the deleted words stay one click away. Miniflux updates only if that is
  turned on. Many keep the first copy. It would also need a per-reader record
  of what was deleted, kept until every reader had polled: the tombstone rows
  that *Tombstones* avoids.

## Images

### Kith-to-Kith

- **Decided:** the reader's **browser fetches each photograph from the
  author's instance**, through a short-lived URL that names the reader and the
  attachment. The bytes never sit on the reader's instance, and the author's
  instance asks `Visibility` on every request. Cross-origin HTTPS images are
  fine; "mixed content" only means http inside an https page.
- **Proposed: the reader's instance mints the URL**, signing with its instance
  key: *"remote actor B may fetch attachment X until T"*. The author's instance
  verifies the signature against B's instance key, applies the own-domain
  rule, and asks `Visibility(B).attachment?(X)`. URLs are minted when the page
  renders and can be valid for minutes, and the feed never has to be refetched
  to renew them. The alternative, where the author's instance puts HMAC URLs
  into the feed, means the reader's instance either refetches every ten
  minutes or shows broken images. This is the one place an asymmetric key
  passes the rule of thumb: the verifier is not the signer, and the message
  travels through a browser.
- On that path only, the author's instance sends
  `Cross-Origin-Resource-Policy: cross-origin`. Non-public media stays
  `private, no-store`. The reader's instance sends
  `Referrer-Policy: no-referrer`.
- **Accepted cost:** the author's instance sees the reader's IP address and
  when they looked. Among friends that is fine. **Later:** a per-instance
  option to proxy images through the reader's own instance without caching
  them.
- **Rejected:** the reader's instance fetching and caching private images
  (acceptable only for public posts), and long-lived HMAC links, Haven's way,
  which leak for ever.

The existing `MediaController` is stricter than Haven's or Micro.blog's: an
opaque id per attachment, `Visibility` on every request, 404 rather than 403,
EXIF stripped twice, and `MediaHelper` the only thing that makes a `src`. Keep
it.

### Images in other people's feeds: a proxy

A subscribed feed's HTML is full of `<img src>` attributes pointing anywhere.
Shown as is, every reader leaks their IP address, browser and reading time to
whoever is on the other end, tracking pixels included. `http://` images break,
and both the `MediaHelper` rule and the `Referer` rule are broken. So,
**Proposed**: a proxy built inside Rails, with `feedbin/privacy-please` as the
reference.

- While sanitising, rewrite every `img[src]`, `video[poster]` and the like to
  `/proxy/<hmac>/<hex url>`. That is Camo's format, so moving to a `go-camo` or
  `camo-rs` service later is a `compose.yml` entry, not a migration.
- Resolve the host once, check the address, connect to that address, and check
  again on every redirect (to stop DNS rebinding and requests to
  `169.254.169.254`, localhost or private ranges). Allow few redirects. Keep
  connect and read timeouts short, because a slow upstream holds a Puma thread.
- Stream the response, and enforce the size cap while streaming rather than
  trusting `Content-Length`. Allow `image/*` only. Send no cookies, no
  referrer and a neutral user agent. A brief disk cache is fine: these are
  public images.
- **A first version can strip feed images** and show a "load images" link.
- **`ssrf_filter` approved 2026-12-05**, to be added with the first code that
  fetches, not before. It does the resolve, check and connect step, and that
  is the part not to write by hand. The same protection is
  owed to *every* request Kith makes to an address somebody else chose: a
  feed URL a member typed, a WebFinger lookup, a key fetch, a remote
  instance. So it is one outbound HTTP client for all of them, not a feature
  of the proxy.

### Turning on a CSP

`config/initializers/content_security_policy.rb` is still the commented-out
Rails default. This is independent of everything above and worth doing first:
`img-src 'self' https:` (or `'self'` plus followed instances), nonces for the
importmap, and `Referrer-Policy: no-referrer` instead of Rails'
`strict-origin-when-cross-origin`, which still sends the instance's host name.

## Comments

- **Decided, already built:** comments are flat, chronological, and live with
  the post on its home instance. No reply-posts: a reply-post on B's blog
  would need A's audience to decide its own visibility.
- **Proposed:** a remote comment is a signed POST to the post's home instance,
  naming the post by its URI. Comments gain a `uri`.
- **Proposed:** a remote actor may comment only where its follow is accepted;
  being able to see a public post is not enough. Members of this instance keep
  today's rule (anyone who can see the post may comment), because the instance
  is the circle.
- **Decided:** a **comment mode** on the post, fixed at publication like the
  audience. Either `audience` (today's behaviour: the audience sees each
  other's comments) or `author_only` (comments are letters to the author). It
  is set per post, because until circles exist there are no audience objects
  to hang it on. A commenter can narrow their own comment to the author only,
  but never widen it. The author sees *"only you can see this"*. Nobody else
  sees a gap or a changed count, because counts come from the visible set.
- **Decided:** the author's reply to a private comment is **not** built. A
  private reply makes a thread, a thread between two people is a DM, and
  `CLAUDE.md` defers DMs; they shouldn't arrive by this route. The private
  letter alone is useful.
- **Decided:** on a **public post, a signed-out visitor sees only the comments
  of commenters on the `internet` rung.** Today they see every commenter's
  name, as plain text, except an invisible member's. When the author is on
  `internet`, that page is indexed, so a `connections_only` member's name and
  words reach a search engine because a friend posted in public. The rung
  that decides whether the open web gets a link to someone also decides
  whether it gets their comment.
- **Decided, and built in #30: the author always sees comments on their own
  post, and is notified of them.** Before it, an invisible member's comment was
  shown only to their connections and the author was not exempt. So an
  invisible member who followed the author, but wasn't followed back, wrote a
  comment nobody but themselves ever saw, and the author's notification was
  suppressed too. `Visibility#comment?` and `#visible_comments` now return
  early for the author. With it, the author can also ask to follow that
  commenter (*A follow request from a comment*). **Blocking, when it comes,
  is asked before this**, or a blocked actor's comment would reach the author
  it was blocked from.
- **Already built:** the author is notified of a new comment, through
  `Visibility#notification?`. No email: Kith sends exactly one, the password
  reset.
- **Proposed: blocking.** A block ends any follow in either direction and
  stops follow requests and comments from the blocked actor, and the blocked
  actor cannot tell. A request that is never answered looks like one not yet
  answered, and a comment they write is shown to them alone. It goes into
  `Visibility`, as an addition.
- The audience picker says what `audience` mode means: *"these people will
  see each other's comments"*.

### A follow request from a comment

**Decided:** people find each other by introduction, never by search or
recommendation. There is no "people you may know" and there are no follower
counts. Seeing each other's comments *is* the introduction.

**Proposed: you may ask to follow anyone whose comment you can see.** The
button beside a commenter's name is a request, not a link: it opens no
profile page, so the rule that nobody is shown a link to a page that would
404 them does not apply. It tells the viewer nothing the comment didn't
already tell them. The ladder still governs everything around it:

- the comment's own visibility already keeps an `invisible` member's comment
  to their connections, who have no need of the button;
- `profile_link?` and `profile?` are unchanged, so a `connections_only`
  commenter can be *asked* but not *browsed*;
- the request names the post it came from, so the person asked sees *"B, from
  A's post Saturday ride"*, and can ignore it or block.

Across instances, the post's home instance includes a commenter's address only
where it shows that commenter's comment. **Later: signed introductions.** A's
instance signs a statement that B and C were both in the audience of post P,
with an expiry, so that C's instance can check the *"from A's post"* rather
than take B's word for it. Never issued for an `author_only` post.

## Content warnings

**Proposed:** one nullable column on posts holding the warning's text; if it
is present, the post is collapsed. Not ActivityStreams' `summary` *and*
`sensitive`: two facts that can disagree are how a post ends up flagged with
no warning to show. The warning covers attached entries too, because they
render inside the post.

## Tombstones

Words are copied (*The promise*), so every copy has to be told when it may no
longer be kept. That happens when:

- a post or comment is deleted, or a whole account is;
- a reader stops qualifying: they unfollow, are removed as a follower, are
  blocked, or one day their paid membership lapses;
- a post is edited, which isn't a deletion, but the copy is now wrong.

Kith has no unpublishing and no narrowing of an audience, so neither of those
is a trigger.

**Who will listen.** Other Kith instances will, because it is our code on the
other end. Third-party feed readers will not: none of them act on a delete,
and a revoked token only stops the next fetch. Search engines and archives,
for public posts, will not either. So tombstones protect the copies on Kith
instances and nothing else (*Feeds* says why feed readers get full text
anyway).

**Proposed: push for speed, reconcile for truth, and no tombstone rows.**

- **Push.** On any trigger, the home instance sends the follower's instance a
  signed POST: *"P is gone"*, *"P changed"* or *"you, B, may no longer see
  anything of A's"*. The follower's instance deletes the copy or refetches it.
- **Reconcile.** Pushes get lost when an instance is down, a job fails or a
  deploy lands mid-delivery. So each follower's instance periodically asks,
  signed as B, *"which of A's posts may B still see?"*, and gets back a list
  of URIs, with an updated time for each. It deletes any copy not on the list
  and refetches anything that has changed. At Kith's size the list is small:
  a few thousand URIs at most.
- **No tombstone rows.** The usual design keeps a "deleted" row in the feed
  until every subscriber has fetched past it. That needs a cursor per
  subscriber, and rows that live for ever on behalf of a subscriber who never
  comes back. With a reconcile, absence from the list *is* the tombstone, so
  *"nothing is soft-deleted"* stays true without an asterisk.
- **The feed alone cannot carry it.** A feed shows the latest N items, so a
  post missing from it may only have aged out. The reconcile list is complete.

This has to be built before the first remote copy exists, not after.

## Borrowed from ActivityStreams, at the edge

- **Decided: keep Kith's own names, and map nothing until something reads
  the result.** ActivityStreams has no verb for a workout, and `phase-two.md`'s
  inventory includes things that are not activities at all (`Measurement`,
  `Snapshot`, `Bookmark`), so a wholesale rename doesn't fit. And with no
  ActivityPub and no Bridgy Fed, nothing on the other end would understand
  `Listen` or `Arrive` anyway. If something ever does, the mapping is one
  constant at the edge.
- **Proposed:** `posts.uri` is a plain, stable URI for the post, not "the
  ActivityPub id", and `CLAUDE.md`'s schema note changes with it. Comments
  gain one. `inReplyTo` names the post a comment is on.
- **Decided, left alone:** `Like`, `Announce`, shared inboxes, and `to`/`cc`
  addressing.

## The reader

- **Proposed:** follow Mastodon and Bluesky accounts by their feeds
  (`https://instance/@user.rss`, `https://bsky.app/profile/<handle>/rss`).
  These carry public posts only, and the follow form says so.
- **Proposed:** credentialed feeds (HTTP Basic, for Haven and similar), with
  the credential encrypted per follow. **Decided:** whatever a member's
  credential fetched is visible to that member alone, while whatever a public
  feed returned may be shared by everyone here who follows the same URL. That
  is the rule from *The promise*, and it agrees with `phase-two.md`'s consent
  rule: it is the member's own credential, and they could have fetched the
  feed themselves.

## Interop

**Decided: not now.** Mastodon and Bluesky users cannot follow Kith, and
Kith does not speak ActivityPub to let them. Anyone can follow an `internet`
member's public feed in a feed reader. Reading Mastodon and Bluesky *from*
Kith is covered under *The reader*.

For when this comes back: the candidate was **Bridgy Fed**, which bridges
public posts only and finds them through microformats2 and webmention, or
through an Atom or RSS feed (not JSON Feed). But it bridges a *domain*, not a
page: a bridged site is one account, found from the domain's home page, and
using the domain itself as the handle means redirecting
`/.well-known/webfinger` to Bridgy Fed, which Kith needs for its own. A
multi-user Kith would need a subdomain for each `internet` member.

## Moving

Three kinds of move, from easiest to hardest.

- **Same domain, new hardware:** move the four SQLite files, `storage/`, and
  `.env` with `AR_ENCRYPTION_*`. The instance key is in the database,
  encrypted, so it moves with it. Then switch DNS. A fresh key is a rotation,
  not a side effect of a move.
- **The instance changes domain.** The domain is the identity, so this is the
  hard one. The old domain stays up for a transition period, serving 301s and
  a move statement signed by the old instance key, published at a well-known
  URL and pushed to subscribers. Advice for operators: choose a domain you
  will keep for years.
- **A member moves to another instance (the main case).** Their export is
  posts, entries and media as JSON Feed plus files, the same format federation
  uses. Importing means "ingest this feed as my own past". Audiences that name
  followers are remapped to remote actors, and anything that cannot be mapped
  arrives as a draft, never published. Followers move by the identity key, so
  the move doesn't need the old instance to cooperate, or even to exist.

## Readers who are not members, and paid access

Two people want to read and comment here without posting here: a creator's
patron (think of a maker on YouTube with posts for paying supporters), and a
friend whose own writing lives somewhere else.

**Proposed: a `reader` rank below `member`.** `members.role` is already a
ranked enum with gaps in its integers, and "may this person post?" is a
question about capability, so `Authority` answers it, not `Visibility`. A
reader can read whatever their follows allow, comment, follow people, and
hold tokens. They cannot write posts or entries, or invite anyone. An admin
moves people between ranks from the console, as now. A rank never widens
`Visibility`, and this one only narrows `Authority`, so neither rule moves.

A reader's own writing lives at their home, whether a blog or another Kith,
and is linked, not copied. That is the self-claimed tier of `actor_links` in
`phase-two.md`: two-way `rel="me"` now, and WebFinger plus the identity key
once federation exists. Once a friend's home instance can comment here
directly, they need no local account at all. So the reader rank is for people
with no Kith of their own, and a bridge for everyone else until federation.

**Decided: an outside source may create a reader, never a member,** and only
on an instance whose owner has connected one. Invites issued one at a time
don't work for a creator with hundreds of patrons. This is the narrow
exception to `phase-two.md`'s *"an identity provider must never be able to
create a member"*, and that sentence gains the clause. What follows from it:

- *"Every member has an inviter except the first"* becomes *"except the
  first, and readers a source created"*.
- **Readers don't count against `member_cap`.** The cap was never about load:
  forty people barely register in SQLite. It is the host saying *"this circle
  is full"*, and it binds the owner too, so that "no more" means no more.
  Patrons are a different population, and counting them would make a creator
  choose between patrons and friends. The door and the cap stay about members.
  A source is stopped by disconnecting it, which isn't another switch.
- **Promoting a reader to member obeys the door and the cap**, or promotion
  becomes the way around them.
- **Open:** how a reader a source created signs in. With the source itself is
  the obvious answer, and it is the other half of the exception, because
  everybody else signs in with a password.

**Built: an admin page, read-only (#29, 2026-12-06).** It shows members by
rank, outstanding invites, the door and the cap, beside what an operator needs
in order to decide to close it: stored files (summed from the blobs), each
SQLite file's size, and the queue's backlog and failed jobs. Kith keeps no
response times, and won't grow a metrics system to have them; Sentry's tracing
is there for that. It is gated on `Authority#administers?`. Changing anything
stays in the console. **Readers become a line on it** when the reader rank
exists, counted apart from members and not against the cap.

****The rest of the paid design.**** Kith never
handles money. A paid audience is filled from an outside source, a
`MembershipSource`: Patreon's v2 API first, then Stripe Payment Links, kept in
step by webhooks plus a nightly reconcile. (Patreon retired v1 and its pledge
webhooks on 2026-10-07, and the end of a paid pledge can arrive as a status
update rather than a delete.) When a membership lapses, the reader leaves the
audience, their tokens are revoked, and their copies are told what they may
no longer keep. `author_only` comments are the likely default for a paid
audience.

## Backups

**Proposed:** encrypt offsite backups with `age`, so the storage provider
cannot read private posts. This belongs in `compose.yml`, not in the app.

## Not doing

Public signup, likes, reposts, ranked feeds and follower counts. Search for
people, and recommendations. Handling money. AT Protocol and ActivityPub.
Threaded comments and reply-posts. Signing posts. Per-actor transport keys.
Caching another instance's private images. Emailing a private key in any form.
Sharing what one member's credential fetched with anybody else. Per-post
switches about where a post may be read. Tombstones in feeds for feed
readers.

## Order

What can be built without building federation, roughly in order. Each is
useful on its own:

1. A CSP and `Referrer-Policy: no-referrer`.
2. ~~The author always seeing comments on their own post~~ (#30), and the
   public-post commenter rule (signed-out visitors see only `internet`
   commenters).
3. Comment modes, and narrowing a comment to the author.
4. Asking to follow from a comment.
5. Blocking.
6. Content warnings.
7. Identity keys generated for every actor, held on the server.
8. The reader rank, and ~~the read-only admin page~~ (#29).

After that, and only once the decisions marked **Open** above are made:
`Visibility` with a remote viewer, push-and-reconcile deletion, stable URIs,
one outbound HTTP client, the instance key and signed requests, WebFinger,
feeds, remote follows and comments, federated images, then moving.
