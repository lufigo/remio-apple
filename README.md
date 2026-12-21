# remio for iPhone, iPad and Mac

SwiftUI client of [remio](https://github.com/lufigo/remio): tasks, notes and the calendar, offline first. One project for
iOS 18 and macOS 15 (D-066), logic in the local package `RemioCore`. Project documentation, decisions and the server are in
[lufigo/remio](https://github.com/lufigo/remio).

```sh
git clone --recurse-submodules https://github.com/lufigo/remio-apple.git
sh Tools/build-rust.sh          # Rust cores from remio-core/ (rustup, about 3 minutes), again after each submodule move
cd RemioCore && swift test
xcodebuild -project Remio.xcodeproj -scheme Remio -destination 'generic/platform=iOS Simulator' build
```

`remio-core/` is the [lufigo/remio-core](https://github.com/lufigo/remio-core) submodule (calendar core, Yjs bridge, shared
test vectors). Move it with `git -C remio-core pull` and commit the new pointer.

Releases: iPhone, iPad and the Mac App Store by hand from Xcode; the Mac DMG with Sparkle from the tag `mac-vX.Y.Z`
(`.github/workflows/release.yml`), created only with the owner's consent.

License: AGPL-3.0 with the exception in `LICENSE-EXCEPTION.md`.
