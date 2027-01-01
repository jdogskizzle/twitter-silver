# Twitter Silver

A native iOS client for Twitter, for sideloading. It needs iOS 15 or later.

It uses no API key. The site runs in a browser page hidden behind the app, logged in as you, and the
app shows the data that page fetches for itself. This version reads only: home, threads,
profiles and search, without ads. It doesn't like, reply or post.

> Twitter's terms don't allow automated access without permission, so using this could get an account
> locked or suspended.

## Install and update

Add this source in SideStore, AltStore or LiveContainer:

    https://github.com/jdogskizzle/twitter-silver/releases/latest/download/source.json

Every push to `main` that passes its tests is published there as a new version.

## Code

- `SilverCore`: parsing and feed logic, with no iOS code. `swift test --package-path SilverCore` works on Linux too.
- `TwitterSilver/Web`: the hidden browser pages. `Bridge.js` copies the site's responses to the app.
- `TwitterSilver/Feed`: loads a feed through one of those pages.
- `TwitterSilver/Views`: the interface. Run with `-demo` to see it with invented tweets.

When Twitter changes something, the parser skips what it doesn't know. If a whole screen stops working,
look first at the operation names in `Bridge.js` and `FeedSource.swift`.

The linker flag `-weak-lswiftWebKit` is there because Xcode 26 links a library that iOS 18 simulators don't
have. Without it the app stops at launch there.
