# Ballast

A Mac app that shows what's filling your disk and clears what developer tools leave behind.

    ./build.sh install   # build, copy to /Applications and open
    ./build.sh run       # build and open from dist/
    ./build.sh release   # make a notarized DMG to share
    swift test

- **Clean up**: Xcode, Docker, Android and Gradle, npm, Bun, pnpm, Go, Homebrew, Python and other caches
- **Projects**: `node_modules`, `.next`, `Pods`, `target` and similar, only when the file that recreates them sits beside them
- **Apps**: each app with the files it keeps in your Library, and what deleted apps left behind. Ballast remembers apps it has seen in `~/Library/Application Support/Ballast/apps.json`
- **Large files** and **Folders**: anything else, which goes to the Trash

Caches are deleted for good. `Guardrail.swift` holds the list of places that may be deleted and is checked before every file removal.
To teach Ballast about another tool, add it to `known` in `Catalogue.swift`, and to `Guardrail.swift` if it's in a new location.
