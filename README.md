# Atlas

**Atlas** is a native macOS menu-bar app (Apple Silicon, zero third-party dependencies) for building fast, reliable **desktop automations** triggered by **keyboard shortcuts**, **multitouch trackpad gestures**, and **physical trackpad corners**.

Everything follows a single unified model: **Trigger → App Scope → Chained Steps**.

![Atlas main window](docs/screenshots/main-window.png)

---

## Features

- **Unified automation model:** Any trigger (**Keyboard**, **Trackpad Gesture**, or **Trackpad Corner**) can run one or more chained steps globally (**All Apps**) or scoped to a specific app.
- **Live menu bar reading:** Reads real menu items directly from the running target app via Accessibility — pick items from a searchable list instead of typing fragile menu paths.
- **Drag-and-drop step reordering:** Reorder chained steps (menu items, synthetic keystrokes, system actions, launch/toggle app, and manual delays) directly in the inspector.
- **Multitouch trackpad gestures + modifiers:** Supports 3/4/5-finger *Swipes*, *Taps*, *Double Taps* (2–5 fingers), *TipTaps* (1–2 fingers), 5-finger *Pinch*, and 4 physical *Corners* (*Tap* or *Physical Click*), with optional keyboard modifiers (`⌃ ⌥ ⇧ ⌘`), a live detector, and automatic macOS gesture conflict warnings.
- **Built-in system & navigation actions:** Mission Control + Spaces, App Exposé, Show Desktop, Previous/Next Space, Previous App, Switch App (`⌘⇥`), Switch Windows in Same App (`⌘\``), Next/Previous Tab (`⌃⇥` / `⌃⇧⇥`), volume, brightness, media controls, screen lock, sleep display, and Dark/Light Mode toggle.
- **Excluded apps for global rules:** Keep an automation enabled across **All Apps** while excluding specific apps (such as design tools or games) where you don't want it to fire.
- **Minimal menu bar footprint:** Clean menu bar dropdown (automation count, pause/resume, settings, quit) with an option to hide the menu bar icon completely — reopen Atlas anytime from Applications or Spotlight to open Settings.
- **Starter templates & fast duplication:** Start from 13 built-in templates, duplicate with `⌘D`, or duplicate directly to another app.
- **Bilingual UI (English & Spanish):** Native Xcode String Catalog (`Localizable.xcstrings`) that automatically follows your macOS language.
- **Backups & launch at login:** Versioned JSON export/import with automatic pre-restore safety backups, configurable step timing, and native `SMAppService` launch at login.

---

## Screenshots

### Multitouch Gestures, Modifiers & Excluded Apps
Combine comfortable trackpad gestures with optional modifier keys (`⌃ ⌥ ⇧ ⌘`) and exclude specific apps from global rules.

![Trackpad gestures with modifiers and excluded apps](docs/screenshots/gestures-modifiers.png)

### Starter Templates
Jump straight in with curated templates for window navigation, Spaces, media controls, and browser tabs.

![Starter templates modal](docs/screenshots/templates.png)

### Settings & Backups
Configure launch at login, menu bar icon visibility, sequence execution delays, JSON backups, and Accessibility status.

![Atlas settings](docs/screenshots/settings.png)

---

## Installation

### Homebrew (Recommended)

```bash
brew install --cask MargeLenders/tap/atlas
```

### Manual Download

1. Download the latest `Atlas-v2.0.0.zip` from [GitHub Releases](https://github.com/MargeLenders/Atlas/releases).
2. Unzip and drag `Atlas.app` into `/Applications`.
3. Open **Atlas** and grant **Accessibility** permission in *System Settings → Privacy & Security → Accessibility*.

---

## Requirements

- **macOS 27** (Apple Silicon)
- **Xcode 27** (if building from source)
- **Zero external dependencies** — built purely with Apple frameworks (`SwiftUI`, `AppKit`, `Carbon`, `CoreGraphics`, `ApplicationServices`, `ServiceManagement`)
- **App Sandbox disabled** (required for reading live menus from other apps, intercepting global shortcuts, and detecting multitouch trackpad gestures)
- **Accessibility permission** in *System Settings → Privacy & Security → Accessibility*

---

## Architecture

```text
Atlas/
├── App/                  # SwiftUI MenuBarExtra entry point, main controller, and settings window
├── Models/               # Unified AtlasAutomation model, triggers, steps, system actions, and templates
├── Services/             # JSON store/migration, CGEventTap shortcut monitor, sequence runner, menu inspector
├── Views/                # 3-column workspace, inspector, visual gesture/corner pickers, templates, and modals
├── PrivateAPI/           # MultitouchSupport.framework isolated behind TrackpadGestureMonitoring protocol
└── Localizable.xcstrings # English & Spanish String Catalog
```

---

## Build & Test from Terminal

```bash
# Build Debug
xcodebuild -project Atlas.xcodeproj -scheme Atlas -configuration Debug build

# Build Release (for /Applications)
xcodebuild -project Atlas.xcodeproj -scheme Atlas -configuration Release build

# Run unit tests
xcodebuild -project Atlas.xcodeproj -scheme Atlas -configuration Debug ENABLE_DEBUG_DYLIB=NO build
xcodebuild -project Atlas.xcodeproj -scheme AtlasTests -configuration Debug ENABLE_DEBUG_DYLIB=NO test
```

---

## Local Data & Backups

Atlas stores your automations locally at:

```text
~/Library/Application Support/Atlas/automations.json
```

Before restoring an external JSON backup, Atlas automatically saves a timestamped safety copy at:

```text
~/Library/Application Support/Atlas/Backups/
```

---

## ☕ Support the Project

If Atlas saves you time every day on macOS and you'd like to support future updates and maintenance, consider buying me a coffee!

<p align="center">
  <a href="https://www.buymeacoffee.com/margelenders" target="_blank">
    <img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="50" width="210">
  </a>
</p>

---

## ⚠️ Disclaimers

- **Personal open-source project:** Atlas is built for personal productivity on macOS and shared openly "as is", without warranties of any kind.
- **Private macOS framework usage:** Multitouch trackpad gesture detection relies on Apple's private `MultitouchSupport.framework`, dynamically loaded and isolated inside `Atlas/PrivateAPI/` so Atlas degrades gracefully without crashing if macOS changes internal APIs in future updates.
- **No sandbox & Accessibility permission:** Atlas runs without the App Sandbox and requires macOS Accessibility permission solely to read live menu items, intercept global shortcuts, and send synthetic keystrokes locally.
- **Privacy:** Atlas is 100% offline. It collects zero telemetry, analytics, or personal data.
- **Gatekeeper / Code signing:** Prebuilt GitHub Releases are not Apple-notarized. On first launch, macOS may ask you to allow the app in *System Settings → Privacy & Security* (or right-click → *Open*).
- **Trademarks:** macOS, Apple Silicon, Mission Control, and Xcode are trademarks of Apple Inc. Atlas is an independent project and is not affiliated with or endorsed by Apple Inc.

---

## 📄 License

Distributed under the **MIT License**. See [LICENSE](LICENSE) for full details.

