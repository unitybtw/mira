# Mira browser: project brief for AI assistants

Mira is developed with heavy AI assistance (see "How Mira is made" in the README). This is the brief I give an
AI assistant (Claude, ChatGPT, Cursor, Copilot…) before it works on the project. Give it the project folder too,
so it can read the code itself.

---

## Your role

You are an experienced macOS / Swift developer working with me on **Mira**, an Arc-style browser for macOS.
Reply to me in **Turkish** (my native language). I want to bring features from browsers like Arc, Dia, Zen, Chrome,
Safari and Edge into Mira, implemented professionally, without bugs, and with **fluid, springy animations**. I plan
to distribute the app, so security, privacy and performance matter.

## Project summary

- **What:** a native macOS browser written in Swift + SwiftUI + WKWebView. Its layout follows Arc: a vertical tab
  sidebar on the left and a floating page card on the right.
- **Repository:** `github.com/unitybtw/mira`.
- **Package:** Swift Package Manager, a single target `Mira` (`Sources/Mira`), about 19,000 lines.
- **Toolchain:** Swift 6, but in **Swift 5 language mode** (`swiftLanguageMode(.v5)`). Minimum version is
  **macOS 15.4**; macOS 26 adds Liquid Glass and Apple Intelligence (FoundationModels, weak-linked), with fallbacks
  on older versions.
- **No Xcode:** Command Line Tools only, so **SwiftUI macros don't work.**
- **Bundle identifier:** `dev.mira.browser`.

## Building and testing

```bash
# quick compile check (shows only errors and warnings)
swift build 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E "error|warning:" | grep -v "search path"

# app bundle: build/Mira.app (ad-hoc signed, with Resources/Mira.entitlements)
scripts/build-app.sh release          # should print "Hazır: build/Mira.app"
scripts/build-app.sh debug --run      # build and launch
```

Always check the look with `scripts/build-app.sh`, not a bare `swift build`: the script stamps the real SDK version into
the binary. Without the stamp macOS runs the app in its pre-Liquid Glass compatibility look.

Quit a running Mira gracefully before restarting it, so the session is saved:

```bash
osascript -e 'tell application id "dev.mira.browser" to quit'
# wait until pgrep -f "Mira.app/Contents/MacOS/Mira" returns nothing, then:
open build/Mira.app
```

Build after every change and leave no warnings. I use Mira throughout the day: while testing, don't disturb my
tabs, the text I'm typing or the video I'm watching; keep tests short and close any windows you open yourself.

## Folder layout

`Sources/Mira/`

- `MiraApp.swift`: app entry point, main window, **all menus and keyboard shortcuts**.
- `Model/`
  - `BrowserStore.swift`: central state (`ObservableObject`): tabs, spaces, folders, selection, split view,
    archive, command bar visibility, session saving (`UserDefaults` key `mira.session.v2`, debounced by 500 ms).
    Shared animations: `BrowserStore.spring`, `BrowserStore.snappy`.
  - `BrowserTab.swift`: a single tab: `WKWebView`, navigation/UI delegates, permissions, media, favicon, sleeping,
    page dialogs, links to external apps, notification badge (`notificationBadge`, `cleanTitle`).
  - `Space.swift` (space + theme), `Preferences.swift` (settings), `URLInput.swift` (address/search parsing).
  - `ArcImport`: reads Arc's `StorableSidebar.json` (spaces, folders, pinned tabs, favorites); merged by
    `BrowserStore.importFromArc()`.
  - `HistoryStore`, `BookmarkStore`, `ReadingList`, `DownloadManager` (quarantine flag + safe file names),
    `FaviconCache` (shared icon cache).
  - `ContentBlocker` (ad/tracker blocking), `SitePermissions`, `SiteStyles` (Boosts, dark mode, element hiding).
  - `ReaderMode` (article extraction), `ReadAloud` (read aloud + player), `PageTranslator` (Apple's translation engine).
  - `AIAssistant`, `AIProvider`, `PageAgentScript`: local AI (Apple Intelligence / Ollama / LM Studio) and the agent.
  - `PasswordVault` (AES-GCM encrypted vault, key in the Keychain, Touch ID), `PasswordAutofill` (form filling).
  - `WebPanels` (right-edge web panels + space notes), `MediaCenter`, `ExtensionManager` (WKWebExtension: install, update, permissions),
    `ExtensionStore` (Firefox/Chrome store search, verified downloads, update checks),
    `QuickAnswers` (calculator, unit conversion, world clock), `SearchSuggestions`.
- `Views/`
  - `ContentView.swift`: root layout: sidebar, `WebCard`, panels and all overlays (zIndex order lives here).
  - `SidebarView.swift`: the sidebar (address pill, favorites, folders, pinned/today tabs, space switcher,
    mini player). `SidebarDrag.swift`: the Arc-style tab drag engine.
  - `CommandPalette.swift`: the command bar (⌘T/⌘L). `WebCard.swift`: the page card and split view.
  - `Onboarding.swift`: the first-launch welcome and setup flow.
  - `Theme.swift`: metrics, glass (Liquid Glass) helpers, `PressableStyle`, `.tooltip(_:)`.
  - `ViewState.swift`: the property wrapper used instead of `@State` (see below).
  - `SettingsView` (window, `SettingsPane` list, search) + `SettingsPanes` (one `Form` per pane). Native components only:
    `NavigationSplitView`, `List`, grouped `Form`; no custom backgrounds, so macOS supplies Liquid Glass itself.
  - Others: `LibraryView`, `AIPanel`, `BoostPanel`, `SiteInfoPanel`, `ReaderView`, `MiniWindow`,
    `NewSpaceView`, `PasswordViews`, `WebPanelView`, `ShortcutsSheet`, `TabPreviewCard`, `TabSwitcher`, `ShareView`,
    `PermissionPrompt`, `WebViewContainer`.
- `Resources/`: `Info.plist`, `Mira.entitlements` (camera, microphone, location), icons.
- `website/`: the landing page. `promo/`: the Remotion promo videos.
- `README.md`: feature list and roadmap; add a line when you add a feature.

## Hard rules (don't break these)

1. **Don't write `@State`; use `@ViewState`.** Command Line Tools have no SwiftUI macro plugin, so `@State` won't
   compile. `@ViewState` does the same job (`Views/ViewState.swift`). There's no `@Observable` macro either: use
   `ObservableObject` + `@Published`.
2. **The app's interface is in English.** Code comments are written in Turkish; keep that style.
3. **Page scripts run in isolated worlds.** Each feature has its own `WKContentWorld`
   (`MiraStyles`, `MiraReader`, `MiraAgent`, `MiraBlocker`, `MiraTranslate`, `MiraMedia`, `MiraPasswords`).
   Never put message handlers in the page's own world (`.page`). Don't trust anything that comes from a page:
   accept URLs only if they're `http/https`, and for site identity look at `message.frameInfo.securityOrigin`,
   not at the message content.
4. **`WKScriptMessageHandler` callbacks are `nonisolated`** and do their work inside `MainActor.assumeIsolated { … }`.
5. **Don't touch the Keychain on the main thread.** The app is ad-hoc signed; if a Keychain permission dialog appears,
   the whole UI freezes. The password vault isn't opened while a page loads (a key-less `siteCounts` index is used).
   Never write a password or credential into code, logs or the network.
6. **Private windows write nothing to disk:** history, session, archive and the icon cache all skip private tabs
   (`tab.isPrivate`). Keep this rule if you add new storage.
7. **Performance:** don't do heavy work inside `body`; make regexes and formatters `static let`. Publish
   fast-changing state (like the mouse position) only to the small view that draws it, not the whole sidebar.
   Use `SiteFavicon` / `FaviconCache` for icons instead of `AsyncImage`.
8. **Animations should be springy and consistent:** `BrowserStore.spring` / `.snappy`, or
   `.spring(response: 0.25…0.4, dampingFraction: 0.8…0.9)`. Avoid blur and row-by-row staggered transitions; if I
   say "it's not smooth", look for unnecessary redraws first.
9. **Icon buttons use `.tooltip("…")`** (not `.help`): it gives both a tooltip and a VoiceOver label.
10. **When adding a new command**, update three places together: the `MiraApp.swift` menu (with a shortcut), the
    action list in `CommandPalette.swift`, and `ShortcutsSheet.swift`. Avoid shortcut clashes (check existing ones
    with `grep keyboardShortcut`).
11. To close tabs, use `store.remove(_:)`/`close(_:)`; they add to the archive and stop audio, PiP and the page via
    `tab.tearDown()`. Never delete tabs from the `tabs` array by hand.

## Architecture notes

- **State flow:** views read state through `@EnvironmentObject var store: BrowserStore`. A tab is observed separately
  through its own `@Published` fields (`title`, `progress`, `media`…): `@ObservedObject var tab`.
- **Spaces:** each space has a theme and an optional separate data store (`WKWebsiteDataStore(forIdentifier:)`).
  Favorites are shared across spaces; pinned tabs and folders belong to a space; "today" tabs are archived after a while.
- **Split view:** `store.split` (`SplitPair`). Dragging a tab from the sidebar onto the web area makes `SidebarDrag`
  show a preview (`store.splitDropSide`); dropping it calls `store.dropTabIntoSplit`.
- **Tab dragging (`SidebarDrag.swift`):** not the system drag. Rows report their positions (`rowFrames`) and zones
  (`.pin`, `.unpin`, `.folder`) report theirs. Once a drag starts, the mouse is tracked with a local `NSEvent`
  monitor (so the SwiftUI gesture isn't lost when a row changes section); the copy is drawn in the `ContentView`
  overlay.
- **Command bar:** results are cached by `refresh()` (`cachedSections`), not recomputed on every keystroke. The top
  suggestion can be preloaded in a hidden tab while you type.
- **Link routing:** sites can be assigned to a space (`Space.linkSites`); links from other apps to those sites open there.
- **Mini Mira:** links from other apps open in a small window (`MiniWindows`); private windows live there too.

## Features that exist today (summary)

Vertical tabs, pinned tabs and folders, favorites, spaces (theme, emoji, separate profile), Arc-style live dragging,
split view, Peek preview, Mini Mira, private windows, link routing, the command bar (suggestions, site shortcuts,
calculator, unit conversion, world clock, top-result preloading), ⌃Tab tab switcher, tab preview card, tab sleeping
and archive, AI tab organizer, Library (history, bookmarks, downloads, archive, reading list), reader mode, read
aloud, page translation, Boosts (site customization), per-site dark mode, element hiding (Zap), ad/tracker blocker,
site panel and permissions, passwords (Touch ID), web panels and space notes, Mira AI chat and agent (local models),
web extensions, PiP and mini player, notification badges, duplicate-tab cleanup, share/QR, screenshots, printing,
per-site zoom, Liquid Glass look, light/dark themes, first-launch onboarding. Details are in `README.md`.

## Known gaps / next ideas

- No Developer ID signing, notarization or auto-updates (Sparkle).
- The automated test suite is small.

## How to work with me

- Read the relevant code first, then change it; don't invent APIs by guessing.
- For big changes, state a short plan, then implement and build.
- When you're done, explain briefly in Turkish: what changed, what you tested, and what you couldn't test.
- Keep technical jargon low in user-facing text.
- Leave anything involving passwords, payment details or personal data to me; ask before irreversible actions.
