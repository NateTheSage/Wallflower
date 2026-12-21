# Wallflower

**Read Reddit like a wallflower: no account, no tracking, and everything you keep stays on your Mac.**

Wallflower is a SwiftUI Reddit reader for macOS, in the spirit of FreeTube. It reads public
Reddit pages the way a logged-out browser does, so there is nothing to sign in to and nothing
you do in the app is tied to an account. Subscriptions, groups, saved posts and history live
only on your Mac.

![Image](Images/image1.png?)

## What it does

- **Browse without an account.** Subreddits, posts, comments, user pages and search, all
  read anonymously.
- **Local subscriptions.** Subscribe to subreddits and sort them into groups. The Home feed
  combines them, and each group has a feed of its own.
- **Save means keep.** Saving a post stores a full copy: the text, the comments, the images
  and Reddit-hosted video. It's still there if the post is deleted or you're offline.
- **History that's yours.** Recently read posts are kept on your Mac. You can turn history
  off or clear it at any time.
- **Bring your data with you.** Import subscriptions and saved items from Reddit's data
  export (CSV), from a text list of subreddit names, or from a Wallflower export. Export your
  whole library to a single JSON file.
- **You decide what's kept.** Cookies can be kept, kept until you quit, or not kept at all.
  Link previews and third-party images are off until you turn them on.

Wallflower is for reading. It doesn't post, comment, vote or send messages.

## Building

You need Xcode 16 or later. The app runs on macOS 12 or later. No Reddit account, app
registration or `secrets.plist` is needed.

1. Open `Wallflower.xcodeproj`.
2. In the Wallflower target's Signing & Capabilities, choose your team and set the bundle
   identifier to one of your own (it ships as the placeholder `com.example.wallflower`).
3. Build and run the Wallflower scheme.

To check whether anonymous access works from your network, run `swift run reddit-probe` in
`Packages/RedditClient`. The package tests run with `swift test` in the same folder.

`docs/anonymous-browsing.md` explains how anonymous access works and what changed from the
original app.

## Coming from RedditOS or Curiosity

Wallflower has its own bundle identifier, so it doesn't see the original app's data. To bring
in your old favorites, choose File > Import Library and pick:

`~/Library/Containers/com.thomasricouard.curiosity/Data/Documents/redditOsData`

(In the file picker, press Shift-Command-G and paste the path.)

## Credits and licence

Wallflower is a fork of [RedditOS](https://github.com/Dimillian/RedditOS) by Thomas Ricouard,
which shipped as Curiosity. It has been substantially modified: sign-in, voting and posting
were removed, anonymous reading was added, and the local library, feeds, saving and
import/export are new. Both the original and this fork are licensed under the Apache License,
Version 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).

Wallflower is an independent project. It is not affiliated with, endorsed by or sponsored by
Reddit, Inc. "Reddit" is a trademark of Reddit, Inc.
