<div align="center">

# remio for iPhone, iPad and Mac

**Tasks, reminders, notes and a calendar on your own server. Native SwiftUI app.**

The Apple client of [remio](https://github.com/lufigo/remio), a self-hosted Apple Reminders–style productivity app.
One project for iPhone, iPad and Mac, offline first, built with SwiftUI.

[Mac download](https://github.com/lufigo/remio-apple/releases) ·
[iPhone and iPad guide](https://lufigo.github.io/remio/docs/en/apps/iphone-ipad/) ·
[Mac guide](https://lufigo.github.io/remio/docs/en/apps/mac/) ·
[Server](https://github.com/lufigo/remio)

[![License: AGPL-3.0](https://img.shields.io/badge/license-AGPL--3.0-blue)](LICENSE)
[![Release](https://img.shields.io/github/v/release/lufigo/remio-apple?include_prereleases&label=mac)](https://github.com/lufigo/remio-apple/releases)
[![iOS 18+ · macOS 15+](https://img.shields.io/badge/iOS%2018%2B%20%C2%B7%20macOS%2015%2B-black)](Remio.xcodeproj)

<img src="fastlane/screenshots/en-US/02-iphone-today.png" height="420" alt="remio on iPhone: the Today list">&nbsp;
<img src="fastlane/screenshots/en-US/06-ipad-detail.png" height="420" alt="remio on iPad: lists, tasks and details">

</div>

## Features

- **Tasks and reminders**: lists, smart lists, subtasks, tags, attachments, repeats and natural-language input.
  Reminders are scheduled on the device, so they arrive offline; on iOS 26.1 and newer urgent ones ring like an alarm
  (AlarmKit), with Complete and Snooze right in the notification.
- **Notes**: real-time collaborative editing with the same document model as the web (Yjs through
  [remio-core](https://github.com/lufigo/remio-core)), live cursors, properties, comments, history, sharing, Markdown
  import and export.
- **Calendar**: agenda, day, week and month views, repeats and time zones, attendees and invitations, subscriptions and
  booking pages.
- **iPad**: three columns, keyboard shortcuts, drag and drop of tasks and attachments.
- **Mac**: multiple windows, a menu bar icon with quick entry, a global shortcut, and updates through Sparkle in the
  DMG build.
- **Accessible**: Dynamic Type, VoiceOver and Reduce Motion; English and Czech.
- **Accounts**: email and password or the OIDC provider your server offers; account deletion in the app.

## Install

| Platform | Where |
|---|---|
| iPhone and iPad (iOS and iPadOS 18+) | App Store, coming soon |
| Mac (macOS 15+) | notarized DMG from [Releases](https://github.com/lufigo/remio-apple/releases), updates itself; Mac App Store coming soon |

The app needs a running [remio server](https://github.com/lufigo/remio#self-hosting): there is no hosted service.

## Build

```bash
git clone --recurse-submodules https://github.com/lufigo/remio-apple.git
cd remio-apple
sh Tools/build-rust.sh    # Rust cores from remio-core/, again after each move of the submodule
(cd RemioCore && swift test)
xcodebuild -project Remio.xcodeproj -scheme Remio -destination 'generic/platform=iOS Simulator' build
xcodebuild -project Remio.xcodeproj -scheme Remio -destination 'platform=macOS' build
```

You need Xcode and Rust from rustup (the version is pinned in `remio-core/*/rust-toolchain.toml`). `build-rust.sh`
builds one XCFramework from both Rust crates and generates their Swift bindings; neither is committed, and without them
neither the package nor the app builds. A debug build talks plain HTTP only to `localhost`; everything else is HTTPS.
Tokens are kept in the Keychain.

Running on a device or with push needs a team with the Push Notifications and Time Sensitive Notifications capabilities
(`Config/Remio.entitlements`).

## Project structure

| Path | Contents |
|---|---|
| `Remio/` | the app: SwiftUI views for iPhone, iPad and Mac, reminders, push, `Localizable.xcstrings` |
| `RemioCore/` | local Swift package: sync engine, network, database (GRDB), notes, calendar; tests run without a simulator |
| `RustFFI/` | one static library re-exporting both Rust crates for every Apple platform |
| `Config/` | entitlements and Info.plist of the App Store and DMG builds |
| `Tools/` | Rust build, Mac DMG, Sparkle tools, App Store screenshots and icon |
| `fastlane/` | App Store listing in English and Czech |
| `remio-core/` | submodule [lufigo/remio-core](https://github.com/lufigo/remio-core): calendar core, Yjs bridge, shared test vectors |

The only Swift dependencies are [GRDB](https://github.com/groue/GRDB.swift) and, in the DMG build,
[Sparkle](https://github.com/sparkle-project/Sparkle). To move `remio-core` to a newer commit:
`git -C remio-core pull`, then commit the new pointer.

## Releases

- **iPhone, iPad and the Mac App Store** are archived and uploaded by hand from Xcode; betas go through TestFlight.
- **The Mac DMG**: a tag `mac-vX.Y.Z` or `mac-vX.Y.Z-beta.N` runs [`release.yml`](.github/workflows/release.yml): the
  `RemioCore` tests, the owner's approval, then a Developer ID build, a notarized DMG and a Sparkle appcast in a draft
  GitHub Release. Publishing the release moves the appcast to the update feed
  ([`mac-feed.yml`](.github/workflows/mac-feed.yml)); betas reach only apps that opted in.

## Contributing

Bug reports about the Apple apps are welcome in [Issues](https://github.com/lufigo/remio-apple/issues). Server, web and
general questions belong in [lufigo/remio](https://github.com/lufigo/remio/issues), where the project documentation and
decisions live too. Every new UI string needs a Czech translation, and changes to sync and recurrence need a test.

## License

[GNU Affero General Public License v3.0](LICENSE) (`AGPL-3.0-only`) with an [exception](LICENSE-EXCEPTION.md) for
Apple's system frameworks. The apps are free in the App Store.
