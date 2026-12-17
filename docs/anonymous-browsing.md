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
5. Local features:
   - local subscriptions (build on favorites; the home feed is one `r/a+b+c` request);
   - local multireddits;
   - locally saved posts and comments, and read history;
   - JSON import and export.
6. Modernize:
   - Swift 6 and async/await instead of Combine;
   - `@Observable` (macOS 14) and `NavigationSplitView`;
   - better video, gallery and Markdown display.

## Open questions

- Will a Mac be connected through Remote Control for building, or will changes be made
  in the cloud and built by hand afterwards?
- Stay macOS only, or also target iPad and iPhone?
