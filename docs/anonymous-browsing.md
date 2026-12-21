# Anonymous browsing: plan and status

Goal: turn RedditOS (now Wallflower) into a FreeTube-style Reddit reader that needs no Reddit account.
Lurker, not poster: read anything public, change nothing on Reddit, and keep
subscriptions, saved posts and history on the device.

## Decisions so far

- **Data access: anonymous, like a logged-out web visitor.** Requests go to
  `www.reddit.com/<path>.json` with Safari's User-Agent and normal browser headers,
  keep Reddit's visitor cookies, and run at a reading pace. No OAuth, no client ID,
  no login.
- **No getting around blocks.** No rotating identities and no impersonating Reddit's
  official apps. If Reddit blocks a network, the app says so plainly.
- **Not chosen:** official app-only OAuth with a client ID each user registers (the
  fallback if anonymous access turns out to be unreliable from home connections), and
  impersonating the Android app as Redlib does (against Reddit's terms, constant upkeep).

## Findings

- **From a cloud server (December 2026), Reddit refuses every anonymous request:**
  `.json` listings, about, search, user profiles and the combined `r/a+b` feed all get
  403 "blocked by network security", whatever the User-Agent. `old.reddit.com` RSS
  redirects to `/login/?reason=lor2`, and `www.reddit.com/r/<sub>/.rss` returns 404 with
  `x-ratelimit-remaining: 0`.
- **We don't yet know what home connections get**, where the app will really run.
  `swift run reddit-probe` answers that (see below).
- **Redlib doesn't use anonymous requests.** It impersonates the official Android app
  (its OAuth client ID, private token endpoint, a list of real app versions, app headers,
  and browser TLS fingerprints). It falls back to the `installed_client` grant with a
  hardcoded client ID, then reads from `oauth.reddit.com`.

## Done (branch `anonymous-browsing`)

- `Packages/RedditClient`: a client that uses only Foundation and needs no account. It:
  - sends browser-style headers and keeps cookies;
  - sends one request at a time, at least 1 s apart;
  - follows Reddit's `x-ratelimit-*` headers;
  - retries 429 (honouring Retry-After) and 5xx with back-off;
  - reports why a request failed: `blocked`, `loginRequired`, `rateLimited`,
    `forbidden(reason:)` (private or quarantined), `notFound`.
- 12 unit tests that run on Linux:
  `docker run --rm -v "$PWD":/pkg -w /pkg swift:6.1-noble swift test`
  from `Packages/RedditClient`.
- `swift run reddit-probe` (from `Packages/RedditClient`): checks which kinds of reading
  work from the current network, using the app's own client.
- Backend's `API.swift` goes through `RedditClient`, with no token handling. Requests
  that would change something on Reddit (vote, save, subscribe) fail immediately and
  send nothing. Backend's minimum is now macOS 12 / iOS 15. The new package needs
  Xcode 16 or later.
- **Not yet built in Xcode.** The changed Backend files were only type-checked on Linux
  against OpenCombine.

- `RedditLibrary` (a second target in `Packages/RedditClient`): everything that replaces
  the Reddit account, kept on the device. It covers:
  - subscriptions, stored in a sorted list. Names are cleaned up from any common form:
    `swift`, `r/swift`, `/r/swift/` or a full reddit.com link;
  - groups of subreddits, standing in for multireddits;
  - saved posts and comments;
  - read history, which can be paused, is capped at 5,000 entries, and moves a revisited
    post to the top;
  - import of its own JSON export, the original RedditOS favorites file, pasted lists and
    `r/a+b+c` links, and the `subscribed_subreddits.csv`, `saved_posts.csv` and
    `saved_comments.csv` files from Reddit's personal data export. Imports only add; they
    never remove or overwrite;
  - `LibraryStore`, which keeps one JSON file in Application Support. Writes replace the
    whole file in one step. An unreadable file is renamed and kept, and a file from a newer
    version opens read-only. On first launch it brings in the original RedditOS favorites
    if it can see them (only under the original bundle identifier; otherwise use Import);
  - `FeedPlan`, which builds the home feed as combined `r/a+b+c/<sort>` requests (split
    when large) and merges the results.
- 35 unit tests for it; 47 in the package in total, all passing on Linux.

## Security and usability review (20 December 2026)

Fixed:
- **Imported files could point links and images anywhere.** For example, a permalink of
  `@evil.example/x` turned `"https://reddit.com" + permalink` into a link to evil.example.
  Now:
  - every library item is checked as it is read or saved: ids must be Reddit ids;
    permalinks must be plain `/r/` or `/u/` paths; links must be http(s); images must be
    https on Reddit's own hosts; text is length-capped;
  - links to reddit.com are built with `RedditWebLink`, which always keeps the host
    www.reddit.com, in the library and in Backend's models;
  - `Subreddit.redditURL` no longer force-unwraps.
- **Request spacing broke when screens asked at the same time** (measured: three requests
  0.00 s apart). Each request now reserves its place before waiting. Tested with real timing.
- **Slowness.** A burst of 4 requests is allowed before the 1-per-second pace. Requests for
  screens that have closed are cancelled, give up their place, and aren't sent.
- **The Safari version in the User-Agent was fixed at 18.2.** It now follows the installed
  macOS (macOS 15.2 gives Safari 18.2; from macOS 26 the numbers match).
- **A damaged library file that couldn't be renamed** made the library read-only without
  saying why. It now reports `unreadableFileKept`.
- The storage file is written compactly; exports stay indented.

New settings (Settings > General > Privacy, not yet built in Xcode):
- **Show link previews**: off by default. When off, a link post shows a plain link, and
  nothing is fetched from the linked site until it's clicked.
- **Reddit cookies**: keep between launches, keep until the app quits (the default), or
  don't keep. Moving away from "keep between launches" deletes the stored Reddit cookies.

Left open at the time, all since done (see "Second round"): errors shown as empty lists,
no "Clear history and cache" option, and the old login code and Keychain tokens.

## Local subscribe, no voting, save offline (20 December 2026)

Nothing in the app sends anything to Reddit any more. In detail:
- **Subscribe** adds the subreddit to the local library. The sidebar's Subscriptions list
  comes from there (right-click to unsubscribe), and quick search filters it.
- **Voting is gone.** Posts and comments show their score only. The Upvote and Downvote
  menu items and the Reply and Report buttons are removed.
- **Save** ("Save offline") downloads the whole post: its JSON with up to 500 comments, and
  its images and gallery from Reddit's media hosts (up to 40 files, 25 MB each). They go to
  Application Support/Wallflower/Saved Posts/<post id>/. Saving again replaces the copy;
  unsaving deletes it. While it downloads the button shows "Saving…", and a failure shows an
  alert. The library's Saved offline screen lists saved posts. Their comments and images come
  from the saved copy when Reddit can't be reached.
- Saving a comment bookmarks it locally (no download).
- Read posts are greyed using the local history; opening a post adds it.
- Backend: `vote`, `save`, `unsave`, `visit`, `subscribe` and `unSubscribe` and their
  `Endpoint` cases are removed, along with `Vote.swift`. `LocalLibrary` connects the
  library and the archive to SwiftUI.
- Package: `SavedPostArchive`, `PostDownloader` and `RedditClient.getMedia` (Reddit media
  hosts only). The test that a gallery link isn't treated as an image found a real bug:
  `www.reddit.com/gallery/…` counted as a media address. Fixed: reddit.com isn't a media host.
- 69 package tests pass; Backend type-checks against OpenCombine on Linux. The SwiftUI
  changes are not built yet (no Mac).

Left for the second round: saving videos and images from other sites, and deleting the
old account screens.

## Second round (20 December 2026)

What changed for the person using the app:
- **Subreddit search works again.** It used a POST-only endpoint, which the read-only
  client refuses; it now uses `GET subreddits/search`.
- **Errors are shown, not empty lists.** Subreddits, feeds, search, comments and user
  profiles say what went wrong (blocked network, rate limit, private subreddit…) with a
  Try Again button. Comments fall back to the saved copy, with a note saying so.
- **No sign-in code is left.** Removed: `OauthClient`, the KeychainAccess dependency,
  `CurrentUserStore`, multireddits, the Profile and Submitted screens, the `redditos://`
  URL scheme, the account endpoints and the debug "copy token" menu. The READMEs no
  longer ask for a `secrets.plist`. (An earlier step deleted the old app's Keychain tokens
  on first launch; Wallflower's own bundle identifier can't reach them, so that was dropped
  in the rename.)
- **New sidebar:**
  - Home, the feed of your subscriptions, built with `FeedPlan` from combined
    `r/a+b+c` listings, is the starting screen.
  - Library: Saved Posts, Saved Comments, History.
  - Groups, in place of multireddits: create, rename, delete, add a subreddit from its
    info popover or by right-clicking a subscription. Each group opens as its own feed.
  - Subscriptions, with a + to search and subscribe.
  - Recently Visited.
- **Favorites are now subscriptions.** Old favorites become subscriptions, on first launch
  or through Import; the separate list is gone, and the old file is kept as
  it was. Subreddit > Subscribe (⇧⌘F) replaces Toggle favorite.
- **History screen**: open a past post (from its saved copy, or fetched by id), remove
  entries, pause or clear history.
- **File > Import Library… / Export Library…** Import takes this app's export, Reddit's
  data-export CSVs, the old favorites file, or a list of subreddit names, up to 50 MB, and
  says what it added. Imported saved posts can then be downloaded from the Saved screen.
  The app's file access changed from read-only to read-write for files the person picks,
  so Export can write.
- **Settings > General > Privacy: Clear History and Cache…** Clears reading history,
  recently visited subreddits, Reddit cookies, cached responses and cached images.
  Subscriptions, groups and saved posts stay.
- **Saving now includes Reddit videos with their sound.** Reddit keeps sound in a separate
  file; both are saved and played together offline. Online, videos play Reddit's stream,
  which has sound (the old code played the silent file).
- **Optional: save images from other sites** (Settings, off by default).

Security and usability pass, fixed:
- **Media downloads** use their own session: no cookies, no cache, no Referer. Redirects
  are only followed to the same kind of address, so a Reddit media link can't bounce the app
  to another site. Files stream to disk and stop as soon as they pass the size limit
  (25 MB per image, 300 MB per video). Pages pretending to be images are refused.
- **Images from other sites** must be https on a public host name: IP addresses, local
  names (`.local`, `.lan`, `localhost`…), other ports and user names are refused, so a post
  can't make the app contact devices on the person's network.
- **Clicked links**: only http(s) links open, everywhere in the window including inside
  Markdown. `file:`, `javascript:` and app links are ignored; `/r/…` links open on
  reddit.com.
- **Markdown images** in posts and comments loaded automatically, so a post could log every
  reader's IP address with an invisible image. They're now shown as links.
- **Third-party images and video thumbnails** (Imgur, YouTube…) loaded as soon as a post or
  list appeared. They now follow the link-preview setting: off means they load on click.
- **Request paths**: subreddit names, typed or from Reddit's data, go into paths. The client
  now refuses paths with anything but plain characters or with `.`/`..` segments, and
  "Go to r/…" only appears for valid names.
- **Crashes on bad data**: flair rendering force-unwrapped Reddit's fields.
- **Opening a user by name** loaded the profile but never its posts or comments.
- "Refresh comments" was enabled only when no post was selected (inverted).
- Changing the sort while a page was loading was ignored; the next-page request no longer
  repeats while one is running.
- Checking whether a post has a saved copy read the whole saved file.

Checks: 78 package tests pass on Linux (one redirect test runs only on macOS); Backend
type-checks against OpenCombine. **The app itself has not been built**: it needs Xcode.

## Next steps

1. Build the app in Xcode 16 and fix what breaks. This round changed many SwiftUI files
   and added three (`GroupViews.swift`, `FeedView.swift`, `LibraryScreens.swift`) to the
   project file by hand.
2. Run `swift run reddit-probe` on a Mac, from a home connection.
3. Try the flows by hand: subscribe, groups, Home, save a video post and play it offline,
   import Reddit's CSVs, export, clear history and cache.
4. Modernize:
   - Swift 6 and async/await instead of Combine;
   - `@Observable` (macOS 14) and `NavigationSplitView`;
   - better gallery and Markdown display.
5. Possibly: NSFW handling (search leaves NSFW subreddits out), a cancel button for long
   saves, and a size limit or clean-up for the saved posts folder.

## Open questions

- Will a Mac be connected through Remote Control for building, or will changes be made
  in the cloud and built by hand afterwards?
- Stay macOS only, or also target iPad and iPhone?

## Rename to Wallflower

- The app, target, scheme, project and source folder are now Wallflower. The bundle
  identifier is the placeholder `com.example.wallflower`, and no development team is set:
  set both to your own before signing.
- Because the bundle identifier is new, the app gets a new sandbox container and can't see
  the old app's files. Old favorites are brought in with File > Import Library from
  `~/Library/Containers/com.thomasricouard.curiosity/Data/Documents/redditOsData`.
- Data lives in `Application Support/Wallflower`. Exports are written with the format name
  `wallflower-library`; exports with the earlier name `redditos-library` still open.
- Temporary media downloads are named `wallflower-media-*`.
- `README.md` and `NOTICE` credit RedditOS by Thomas Ricouard (Apache 2.0), describe the
  changes, and say the project isn't affiliated with Reddit, Inc.
- New icon: a pink flower peeking in from the corner of a sage-green square, drawn in
  `Images/brand/icon.svg`, with every size rendered into the asset catalog. The old icon
  and its Sketch file are gone.
- The colours named after Reddit (RedditBlue, RedditGold, RedditGray) are now Fern, Pollen
  and Mist, taken from the icon; the accent colour is sage instead of Reddit orange.
- `Images/brand/social-preview.png` is the repository's social image.
