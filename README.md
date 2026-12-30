# Rerun

An Apple TV app for watching Twitch, built around VODs. Personal use, not made by or connected with Twitch.

Needs tvOS 18 or later. On tvOS 26 with an Apple TV 4K (2nd generation or later) it uses Liquid Glass, and frosted material elsewhere. There are no packages to install.

## Install

1. Download `Rerun-unsigned.ipa` from this repository's Releases page.
2. Sign it with your own certificate and install it on the Apple TV with the tool you normally use.

Every push to `main` that changes the app rebuilds it and replaces that download.

With Xcode 26 instead: open `Rerun.xcodeproj`, pick your team under Signing & Capabilities, change the bundle identifier from `com.example.Rerun`, and press Run.

## Sign in

The app shows a QR code. Scan it, check that the letters match, and approve on your phone. The app never sees your password. The token stays in this Apple TV's Keychain and goes only to Twitch. Signing out also cancels it on Twitch's side.

## The remote

The player is Apple's own, so it works like the Apple TV app:

| Press | What happens |
| --- | --- |
| Left or right | Back or forward 10 seconds. Press quickly several times and each skip gets longer, up to 2½ minutes |
| Centre | Pause, then swipe to scrub |
| Down | Info, and Chapters: a still for each game and every ten minutes or so, to jump to |
| Up, then a transport bar button | Quality, speed, "Watch From the Start" on live streams |

Hold the centre button on any video for Add to Watch Later, Play From the Beginning, Mark as Watched and Go to Channel.

## What it can't do

- Video needs Twitch's private API, the one its website and TV apps use, because the public one doesn't offer playback. Twitch doesn't support other apps doing this and can change it without notice.
- Channels decide how long to keep past broadcasts. The app shows everything the website does, including highlights and uploads, but not what Twitch has deleted.
- A few broadcasts have copy protection and only play in the official app.
- Ads: the app picks a copy of each stream that Twitch hasn't put ads in, and moves if a break starts. If every copy has one, it mutes and covers it. Turn this off in Settings. Sponsor spots that streamers show themselves are part of the video.
- There's no chat.

## If something breaks

Run the "Check against Twitch" workflow from the Actions tab. It runs the app in a simulator, tries every query, plays a video and a live stream, and saves the results with screenshots to a `checks` branch. Every query is in `Rerun/Twitch/Queries.swift`.

GitHub runs this for free while the repository is public. In a private one, macOS minutes count ten times over against the monthly allowance.
