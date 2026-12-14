# Clean

Sideloaded iPhone app that cleans up Gmail and the photo library. Every deletion is previewed first and can be undone.

## Build

GitHub Actions builds an unsigned IPA on every push to `main` (`.github/workflows/build.yml`). Download the `Clean-unsigned` artifact from the run, then sign and install it with ESign.

The Xcode project is generated from `project.yml` with XcodeGen. Don't commit an `.xcodeproj`.

## Version 1 build order

1. Repo, project and workflow; empty app installs through ESign
2. Google sign-in test build
3. Gmail search, sender grouping, preview, move to Trash
4. Unsubscribe, archive, Spam/Trash cleanup
5. Photos access, plus screenshot and screen recording cleanup
6. Duplicate and similar photo finder
7. Live Photo converter
8. Video compressor
9. Results log, export/import, polish

## Debugging

The signing profile allows no debugger. Use Settings > Log in the app, and export it from there.
