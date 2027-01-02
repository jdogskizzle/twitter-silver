# Twitter Silver

A native iOS client for Twitter, for sideloading. It needs iOS 15 or later.

It uses no API key. The site runs in a browser page hidden behind the app, logged in as you, and the
app shows the data that page fetches for itself, without ads.

- **Native:** home, threads, profiles, search, trends, notifications, bookmarks, lists, communities by link,
  followers, and who Retweeted or liked a Tweet.
- **Actions:** tweet, reply, quote, threads, photos, GIFs and video, like, Retweet, bookmark and follow. The app
  presses the site's own button in the hidden page, once for each tap. If it can't, it offers the site's page.
- **On Twitter's own pages, inside the app:** messages, polls, scheduling, deleting, muting, blocking, reporting
  and editing your profile.
- **Videos** play in the feed when tapped, and full screen with a swipe up for the next: from the timeline, or
  the ones Twitter's own viewer picks.
- **Accounts:** several at once on iOS 17 or later, each in a browser store of its own.
- **Tweets you've seen** are left out when "For you" is refreshed, unless Settings says otherwise.
- **Blocked regions** keep accounts based in chosen countries off the timelines, as far as Twitter's limit on
  looking them up allows.
- **Country flags** next to names, from Twitter's "About this account". This is the one thing the app asks for
  itself: once for each account you see, kept for 30 days. Settings can turn it off.

> Twitter's terms don't allow automated access without permission, so using this could get an account
> locked or suspended.

## Install and update

Add this source in SideStore, AltStore or LiveContainer:

    https://github.com/jdogskizzle/twitter-silver/releases/latest/download/source.json

Every push to `main` that passes its tests is published there as a new version.

## Code

- `SilverCore`: parsing and feed logic, with no iOS code. `swift test --package-path SilverCore` works on Linux too.
- `TwitterSilver/Web`: the hidden browser pages. `Bridge.js` copies the site's responses to the app; `Actions.js` presses its buttons.
- `TwitterSilver/Feed`: loads a feed through one of those pages.
- `TwitterSilver/Views`: the interface. Run with `-demo` to see it with invented tweets.

When Twitter changes something, the parser skips what it doesn't know. If a whole screen stops working,
look first at the operation names in `Bridge.js` and `FeedSource.swift`.
