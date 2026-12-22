<p align="center"><img src="Images/brand/icon-256.png" width="128" height="128" alt="Wallflower app icon: a pink flower peeking in from the corner of a sage-green square"></p>

# Wallflower

[![CI](https://github.com/NateTheSage/Wallflower/actions/workflows/ci-status.yml/badge.svg)](https://github.com/NateTheSage/Wallflower/actions/workflows/ci.yml)

**Read Reddit like a wallflower: no account, no tracking, and everything you keep stays on your Mac.**

Wallflower is a SwiftUI Reddit reader for macOS, in the spirit of FreeTube. It reads public
Reddit pages the way a logged-out browser does, so there is nothing to sign in to and nothing
you do in the app is tied to an account. Subscriptions, groups, saved posts and history live
only on your Mac.

![Wallflower: read Reddit like a wallflower](Images/brand/social-preview.png)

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
GitHub Actions runs the package tests on macOS and Linux and builds the app (unsigned) for
every push and pull request; see `.github/workflows/ci.yml`. If no Apple silicon Mac picks
up a macOS job, the same job runs on an Intel Mac instead.

`docs/anonymous-browsing.md` explains how anonymous access works and what changed from the
original app.

## Look

The icon is a flower peeking in from the corner: there, quietly, without taking part. Its
source is `Images/brand/icon.svg`; the PNGs in `Wallflower/Assets.xcassets/AppIcon.appiconset`
are rendered from it. The app's colours come from the icon:

| Name | Light | Dark | Used for |
|---|---|---|---|
| Accent | `#4E7057` | `#93B99D` | Selection, focus, saved state |
| Fern | `#4E7057` | `#4E7057` | Sidebar tints, flair, original-poster mark |
| Pollen | `#E0A93A` | `#E0A93A` | Highlighted sidebar items |
| Mist | `#D7D8DF` | `#444446` | Placeholders |

Also in the icon: sage `#7F9E86` and petal pink `#F2B8C4`. Headings in the social image are set
in Fraunces, and body text in Inter.

The repository's social image is `Images/brand/social-preview.png` (1280 × 640). GitHub
doesn't read it from the repository: upload it under Settings > General > Social preview.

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
