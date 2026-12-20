# RedditOS
A SwiftUI Reddit client for macOS

![Image](Images/image1.png?)

## About

This project is about two things:
1. Building a good Reddit client. 
2. Building a good macOS application using mostly SwiftUI.

You'll need the latest version of Xcode 12 and macOS Big Sur to build it and enjoyt it. 
You can also download a pre built version in the release section if you don't want to build it youself. 

I'm planning to drop Big Sur in the near future to focus execlusively on SwiftUI 3 + macOS Monterey. 
SwiftUI 3 add a ton of features, polish and performance improvements that this application can't live without.

## Dev environment

You need Xcode 16 or later and macOS 12 or later. No Reddit account, app registration or `secrets.plist` is needed: the app reads public Reddit pages the way a logged-out browser does, and keeps subscriptions, saved posts and history on your Mac. See `docs/anonymous-browsing.md` for how it works.

To check whether anonymous access works from your network, run `swift run reddit-probe` in `Packages/RedditClient`.

