# Anonymous browsing: plan and status

Goal: turn RedditOS into a FreeTube-style Reddit reader that needs no Reddit account.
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
    version opens read-only. On first launch it brings in the original RedditOS favorites;
  - `FeedPlan`, which builds the home feed as combined `r/a+b+c/<sort>` requests (split
    when large) and merges the results.
- 35 unit tests for it; 47 in the package in total, all passing on Linux.
- Not yet used by the app: that comes with the UI work below.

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

Still open:
- Errors still show as empty lists (to fix in the UI work).
- The vote, save and subscribe buttons still show and fail (to be removed in the UI work).
- No "Clear history and cache" option yet.
- The old login code and Keychain tokens are still there (to be removed in the UI work).

## Next steps

1. Run `swift run reddit-probe` on a Mac, from a home connection.
2. Build the app in Xcode and fix whatever the Backend change breaks.
3. Remove the account features:
   - `OauthClient`, the KeychainAccess dependency, `secrets.plist` and the
     `redditos://auth` URL handling;
   - the account parts of `CurrentUserStore`;
   - the Profile, Saved and Submitted screens, and the account subscriptions and
     multireddits in the sidebar;
   - the vote, save and subscribe buttons and menu items (in `RedditOsApp.swift`,
     `PostVoteView`, `SubredditPostRow`, `CommentVoteView`, `CommentActionsView`,
     `PostDetailActions*`, `SubredditAboutPopoverView`, and the Post and Comment
     view models);
   - `Endpoint` cases `me`, `mineSubscriptions`, `mineMulti`, `vote`, `visits`, `save`,
     `unsave`, `subscribe` and `accessToken`.
4. Show `RedditClientError` messages where lists would otherwise be empty.
5. Connect `RedditLibrary` to the app: sidebar subscriptions and groups, a home feed,
   local Subscribe and Save buttons, Saved and History screens, and Import/Export menu items.
6. Modernize:
   - Swift 6 and async/await instead of Combine;
   - `@Observable` (macOS 14) and `NavigationSplitView`;
   - better video, gallery and Markdown display.

## Open questions

- Will a Mac be connected through Remote Control for building, or will changes be made
  in the cloud and built by hand afterwards?
- Stay macOS only, or also target iPad and iPhone?
