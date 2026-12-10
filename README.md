# Ballast

A Mac app that shows what's filling your disk and clears what developer tools leave behind.

**[Download the latest version](https://github.com/jfmow/ballast/releases/latest)** for macOS 15 or later. (Notarized by Apple)

[![A tour of Ballast: builds fill a disk, then Ballast shows what they left and clears it](docs/promo.webp)](https://cdn.jsdelivr.net/gh/jfmow/ballast@c1d9ea4d9e/docs/promo.mp4)

## What it finds

- **Developer tools**: Xcode, Docker, Android and Gradle, npm, Bun, pnpm, Go, Homebrew, Python and other caches
- **Project builds**: `node_modules`, `.next`, `Pods`, `target` and similar, only when the file that recreates them sits beside them
- **Apps**: each app with the files it keeps in your Library, and what deleted apps left behind
- **Large files and folders**: your disk with the biggest things first

## In the menu bar

Ballast shows how much space is free in the menu bar. Click it for free and used space and **Quick clean**, which clears the kinds of cache you tick in one go. Only things your tools bring back are on at first. Project builds idle for 30 days and emptying the Trash are there to turn on.

Tick **Open at login** in the same panel and Ballast starts in the menu bar, with no window or Dock icon. To save power it never reads the whole disk from there: free space is checked once a minute, and Quick clean measures only its own folders when you open it. The full scan runs when you open Ballast's window. To hide the menu bar item, turn off Ballast > Show in Menu Bar.

![Ballast's overview, with a bar of what's using the disk and a card for each tool](docs/screenshot.png)

## Install

1. Open the DMG and drag Ballast to Applications.
2. In System Settings > Privacy & Security > Full Disk Access, turn on Ballast, then reopen it. Without this, some sizes are too low.

The app is built for Apple silicon and Intel, but hasn't been tested on an Intel Mac yet.

## What happens when you clear something

Ballast shows the full list and asks before it removes anything. Quick clean shows the size of each kind of cache you've ticked, and clears them when you click Clean.

- **Comes back**: caches and build output that your tools download or build again. These are deleted for good.
- **Check first**: things that may not come back. Docker images, containers and volumes, simulators and some caches are deleted for good. Others, such as Xcode archives and Android emulators, go to the Trash.
- **Files, folders and apps you pick yourself** go to the Trash, except caches your tools can rebuild.

Photos, Music and TV libraries can't be selected.

Ballast makes no network requests of its own. It remembers the apps it has seen in `~/Library/Application Support/Ballast/apps.json`, so it can recognise their files after you delete them.

## Build it yourself

You need a recent Xcode with Swift 6.

    ./build.sh install   # build, copy to /Applications and open
    ./build.sh run       # build and open from dist/
    swift test

`./build.sh release` makes the notarized DMG. It needs a Developer ID certificate and a saved `notarytool` login, so change the team ID in the script to your own.

To teach Ballast about another tool, add it to `known` in `Sources/BallastCore/Catalogue.swift`. If it's in a new location, add that to `Guardrail.swift` too, which decides what may be removed and is checked before every file removal.

## Licence

[MIT](LICENSE)
