# Contributing to Mira

Thanks for your interest in contributing to Mira!

## Development Setup

You only need macOS 15.4+ and Xcode Command Line Tools (no full Xcode required):

```bash
git clone https://github.com/unitybtw/mira.git
cd mira
scripts/build-app.sh debug --run
```

## Quick Compile Check

```bash
swift build 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E "error|warning:" | grep -v "search path"
```

Please make sure your changes build cleanly with zero warnings before opening a pull request.

## Conventions & Rules

1. **Use `@ViewState`, not `@State`.** Because Command Line Tools do not include SwiftUI macro plugins, `@State` will not compile. Use `@ViewState` (`Sources/Mira/Views/ViewState.swift`) and `ObservableObject` / `@Published` instead of `@Observable`.
2. **Keep scripts isolated.** Every feature script runs in its own `WKContentWorld`. Never register `WKScriptMessageHandler`s in `.page`. Validate URLs (`http`/`https` only) and check `message.frameInfo.securityOrigin`.
3. **Protect private windows.** Never persist history, session state, archive entries, or favicon cache data for tabs where `tab.isPrivate == true`.
4. **Never touch Keychain on the main thread** during page loads (the ad-hoc signed app can deadlock the UI if a Keychain prompt appears).
5. **Animations & performance.** Reuse `BrowserStore.spring` / `BrowserStore.snappy`. Avoid heavy work inside SwiftUI `body`, make regexes/formatters `static let`, and use `SiteFavicon` / `FaviconCache` instead of `AsyncImage`.
6. **New commands.** When adding a keyboard shortcut or command, update `MiraApp.swift`, `CommandPalette.swift`, and `ShortcutsSheet.swift` together, checking for shortcut conflicts.
7. **Closing tabs.** Always use `store.remove(_:)` or `store.close(_:)` so tabs are properly archived and torn down.

## Pull Requests

- Keep PRs focused and small.
- Describe what changed, how you tested it, and include screenshots/clips for UI changes.
- Report security issues responsibly instead of posting sensitive details publicly.
