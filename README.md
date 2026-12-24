<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/AppIcon-Dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="Resources/AppIcon-Light.png" />
    <img src="Resources/AppIcon-1024.png" width="112" height="112" alt="Mira Browser Icon" />
  </picture>
</p>

<h1 align="center">Mira</h1>

<p align="center">
  A fast, native, Arc-inspired macOS browser built with Swift, SwiftUI, and WebKit.<br />
  Privacy-first, local AI built in, zero Xcode required to build.
</p>

<p align="center">
  <a href="https://mira-browser.vercel.app"><strong>🌐 Live Website &amp; Interactive Preview</strong></a> &middot;
  <a href="#requirements">macOS 15.4+</a> &middot;
  <a href="#build--run">Swift Package Manager</a> &middot;
  <a href="#license">MIT License</a>
</p>

<p align="center">
  <a href="https://mira-browser.vercel.app">
    <img src="website/assets/mira-split.jpg" width="900" alt="Mira browser running on macOS with Split View and Liquid Glass Command Bar" />
  </a>
</p>

---

## How Mira is made

**Mira is heavily AI-assisted.** Most of the code, the website and the promo video were written with Claude (Anthropic's AI model), working from my direction. I decide what gets built, use Mira as my daily browser, test every change, and report what's broken until it's fixed.

[AI_PROMPT.md](AI_PROMPT.md) is the project brief I give the AI so it understands the codebase and its rules. If you review the code or contribute, please keep this in mind and give it the same scrutiny you'd give any generated code. Bug reports are very welcome.

## Overview

**Mira** is an open-source macOS browser focused on calm productivity, fluid spring-animated UI, and strict privacy. It combines a vertical tab sidebar, Spaces with separate profiles, a floating page card, and an on-device AI assistant — all running natively on WebKit (`WKWebView`).

- **Native & lightweight** — Pure Swift + SwiftUI + WKWebView (~19k lines, single SPM target).
- **Smooth by design** — Consistent spring animations, floating card layout, and Liquid Glass support on macOS 26+.
- **Private by default** — Built-in ad/tracker blocker, ephemeral private windows, isolated content worlds, and local-only AI.
- **No Xcode required** — Builds cleanly with Xcode Command Line Tools.

> **Status:** Active early development. Notarized Developer ID builds and auto-updates (Sparkle) are on the roadmap.

## Features

### Tabs, Spaces & Navigation
- **Vertical Tabs & Folders** — Pinned tabs, collapsible folders, global favorites grid, and "Today" tabs with automatic archiving.
- **Arc-style Live Tab Dragging** — Drag tabs smoothly within the sidebar, into folders, across pin dividers, or onto the web view to split.
- **Spaces (Workspaces)** — Distinct color themes, SF Symbol or emoji icons, custom color picker, swipe switching, and optional isolated cookie/data profiles (`WKWebsiteDataStore`).
- **Split View** — Side-by-side browsing with a draggable divider, swap/expand controls, and session persistence.
- **Link Routing (Air Traffic Control)** — Assign domains to Spaces so links opened from other apps automatically land in the right workspace.
- **Command Palette (`⌘T` / `⌘L`)** — Address bar, live search suggestions, site shortcuts (`yt`, `w`, `gh`, …), calculator, unit converter, world clock, tab/bookmark/history search, and top-site preloading. Completes sites as you type (`⇥` or `→`), ignores accents (`istanbul` finds `İstanbul`), and finds commands and settings by name.
- **Multi-Tab Selection** — `⌘`-click or `⇧`-click tabs in the sidebar, then drag, pin, group, file into a folder, move to another space, copy links, or close them together.
- **Undo Close** — Closing several tabs, a group, or a pinned tab offers a one-click Undo. `⇧⌘T` brings tabs back to their old place, group, and split, with their back history and scroll position.
- **Peek & Mini Mira** — Shift-click links to preview over the current page; external links open in a lightweight mini window.
- **Clear Error Pages** — When a page can't open, Mira says why and what to do, and reopens it by itself once you're back online.
- **Back/Forward History** — Hold or right-click the arrows to jump to any earlier page.
- **Find in Page (`⌘F`)** — Shows how many matches there are and which one you're on, in private and small windows too.
- **Page Menu** — Right-click a link to open it in a new tab, beside the page, in a preview or in a private window; save images, search for or explain selected text, and inspect elements.
- **Rename Tabs** — Give a tab your own name; it stays when the page changes and after you reopen Mira.
- **Search Shortcuts** — Type a keyword and your search to go straight to a site's results; add your own in Settings.
- **Tab Switcher (`⌃Tab`)**, **Tab Hover Previews**, **Tab Sleeping** (memory saver), **Duplicate Tab Cleanup**, and **Unread Notification Badges**.

### Privacy & Security
- **Built-in Ad & Tracker Blocker** — Blocks ~140 ad domains and ~70 tracker domains, hides cookie banners (optional), and skips YouTube ads, with per-site toggles.
- **Private Windows (`⇧⌘N`)** — Ephemeral non-persistent data store; nothing is written to history, session, archive, or favicon cache.
- **Pop-up Blocker** — Pages can't open windows without a click, and one click opens one window. Allow a site from the notice or the lock icon.
- **Download Guard** — A page gets one download without asking; more need a click or your permission, including through pop-ups.
- **HTTPS First** — `http://` pages open over HTTPS when the site supports it, and fall back when it doesn't (optional).
- **Honest Address Bar** — A page can't show another site's address before that site has answered, and long hosts keep their real ending visible.
- **History That Expires** — Keep history forever, or have older visits deleted after a year, three months, a month, a week or a day.
- **Site Info Panel** — TLS security info, camera/microphone/location/screen-share permissions, per-site JavaScript and blocker toggles, zoom level, and site data clearing.
- **Password Vault (`⌥⌘K`)** — AES-GCM encrypted local vault with the key stored in Keychain, Touch ID autofill, strong password generator, and CSV import (Apple Passwords / Chrome / Safari). Passwords are matched with macOS's public suffix list, so shops or pages that only share a host (such as `*.myshopify.com`) never see each other's.
- **Isolated Content Worlds** — Feature scripts (styles, reader, agent, blocker, translator, media, passwords) run in dedicated `WKContentWorld`s, separate from `.page`.
- **Safe Downloads (`⇧⌘J`)** — Pause, resume and retry with time left, automatic macOS quarantine metadata, and sanitized filenames.
- **Links Without Trackers** — Copied and shared links drop `utm_…`, `fbclid` and similar parts (optional).

### Local AI (100% On-Device)
- **Mira AI Chat (`⌘E`)** — Chat with the current page using **Apple Intelligence** (macOS 26+), **Ollama**, or **LM Studio**. Page content never leaves your Mac.
- **Mira AI Agent (`⇧⌘E`)** — Let a local model navigate, search, click, type, scroll, and read pages with live step tracking. Requests confirmation before risky actions (purchase, send, delete, login, or carrying information to a site you didn't mention) and never types into password or card fields.
- **AI Tab Organizer (`⌥⌘E`)** — Groups today's open tabs into collapsible, Turkish/English-named topic clusters using only sanitized titles and hostnames (never query strings or private tabs). Includes one-click **Undo**, **AI Rename**, and a domain-based fallback when no AI model is running.

### Reading, Customization & Media
- **Reader Mode (`⇧⌘R`)**, **Read Aloud (`⌥⌘R`)** with mini player & speed controls, and **On-Device Page Translation (`⌥⌘T`)**.
- **Boosts (`⇧⌘B`)** — Per-site fonts, color tints, custom CSS, **Per-Site Dark Mode (`⌥⌘N`)**, and **Zap Element Hiding (`⌥⌘X`)**.
- **Library (`⇧⌘L`)** — Bookmarks (with Chrome/Arc/Brave/Edge & HTML import/export), grouped History (`⌘Y`), Reading List (`⌥⌘L`), Downloads, and Archive.
- **Move from Arc** — Bring over spaces (with colors and emoji), folders, pinned tabs, and favorites in one step. It only reads Arc's sidebar file, and running it again adds just what's missing.
- **Web Panels & Space Notes (`⌥⌘P`)** — Persistent right-edge mobile/desktop web panels and per-space notes.
- **Media Controls** — Tab mute indicators, sidebar mini player, and automatic Picture-in-Picture when leaving an active video tab.
- **Extensions** — Search and add Firefox add-ons in Settings, or open an extension's page on the Chrome Web Store or addons.mozilla.org and choose **Add to Mira**. Downloads are checked against the store's SHA-256, permissions are shown before anything is added, and updates keep the extension's data. `.zip`, `.crx`, `.xpi` and unpacked folders work too. Extensions that need APIs WebKit doesn't have (such as blocking `webRequest`) are marked.
- **Screenshot (`⇧⌘2`)** — The page freezes while you drag out an area, then copy it or save it to Downloads. **Full Page** captures everything from top to bottom, not just what's on screen.
- **Open Files (`⌘O`)** — Web pages, PDFs, images and text files on your Mac, from the menu or by typing a path such as `~/Desktop/notes.pdf`.
- **Save Page As (`⌥⌘S`)** — As a single-file web archive, a PDF or HTML. **View Page Source (`⌥⌘U`)** shows it with colors, line numbers and search.
- **Share & QR Code (`⇧⌘U`)**, **Print / PDF (`⌘P`)**, **Copy as Markdown (`⌥⇧⌘C`)**, and **Web Inspector (`⌥⌘I`)**.

## Requirements

- **macOS 15.4** or later (macOS 26+ enables Liquid Glass and Apple Intelligence)
- **Swift 6 toolchain** (Xcode Command Line Tools are enough — no full Xcode installation needed)

## Build & Run

```bash
git clone https://github.com/unitybtw/mira.git
cd mira

# Build and launch debug app bundle (build/Mira.app)
scripts/build-app.sh debug --run

# Or build release bundle
scripts/build-app.sh release
```

Quick compile check (errors and warnings only):

```bash
swift build 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E "error|warning:" | grep -v "search path"
```

Regenerate the app icon:

```bash
scripts/make-icon.sh
```

> **Note:** `scripts/build-app.sh` ad-hoc signs `build/Mira.app` with `Resources/Mira.entitlements` (camera, microphone, location).

## Keyboard Shortcuts

Press `⌘/` inside Mira to open the searchable shortcuts sheet.

| Shortcut | Action |
|---|---|
| `⌘T` / `⌘L` | New tab / Command palette & address bar |
| `⌘O` / `⌥⌘S` | Open a file / Save page |
| `⌘W` / `⇧⌘T` | Close tab / Reopen closed tab |
| `⇧⌘N` | New private window |
| `⌃⌘N` | New Space |
| `⌘S` | Toggle sidebar |
| `⌘D` / `⇧⌘D` | Pin tab / Toggle favorite |
| `⌘1…9`, `⌥⌘↑ ↓` | Switch tabs |
| `⌃Tab` | Recent tab switcher |
| `⌃1…9`, `⌥⌘← →` | Switch Spaces (or two-finger swipe on sidebar) |
| `⌃⇧=` / `⌃⇧-` | Split view with new tab / Close split |
| `⌘E` / `⇧⌘E` / `⌥⌘E` | Mira AI chat / AI agent / Organize tabs with AI |
| `⇧⌘R` / `⌥⌘R` / `⌥⌘T` | Reader mode / Read aloud / Translate page |
| `⇧⌘B` / `⌥⌘N` / `⌥⌘X` | Boost / Per-site dark mode / Zap element |
| `⌃⌘B` / `⌥⌘L` / `⌥⌘B` | Add bookmark / Reading list / Show bookmarks |
| `⇧⌘L` / `⌘Y` / `⇧⌘J` / `⌥⌘K` | Library / History / Downloads / Passwords |
| `⌘R` / `⌃⌘R` | Reload / Reload without cache |
| `⌥⌘P` | Notes & Web Panels |
| `⇧⌘K` | Clear Today tabs |
| `⇧⌘M` | Mute / unmute tab |
| `⌘F` / `⌘G` / `⇧⌘G` | Find in page / Next / Previous |
| `⌘=` / `⌘-` / `⌘0` | Zoom in / out / reset (per site) |
| `⇧⌘U` / `⇧⌘2` / `⌘P` | Share & QR / Screenshot / Print / PDF |
| `⌘/` | Keyboard shortcuts sheet |
| `⌘,` | Settings |

## Project Structure

```text
Sources/Mira/
├── MiraApp.swift          # App entry point, main window, menus, and shortcuts
├── Model/                 # BrowserStore, BrowserTab, Space, AI, PasswordVault, etc.
└── Views/                 # Sidebar, SidebarDrag, CommandPalette, WebCard, Settings, etc.
Resources/                 # Info.plist, Mira.entitlements, AppIcon
scripts/                   # build-app.sh, make-icon.sh
website/                   # Landing page
promo/                     # Remotion promo video project
```

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

Important technical notes:
- This project targets **Swift 5 language mode** (`swiftLanguageMode(.v5)`) with Command Line Tools only. Because SwiftUI macro plugins aren't available without Xcode, use `@ViewState` (`Sources/Mira/Views/ViewState.swift`) instead of `@State`, and `ObservableObject` + `@Published` instead of `@Observable`.
- Never place `WKScriptMessageHandler`s in the `.page` content world — use a dedicated isolated `WKContentWorld`.
- Never persist private tab data (`tab.isPrivate`) to history, session, archive, or favicon cache.
- Keep `swift build` clean with zero warnings.

## Roadmap

- [ ] Developer ID signing & notarization
- [ ] Auto-updates via Sparkle
- [ ] Expanded automated test suite

## License

Released under the [MIT License](LICENSE).
