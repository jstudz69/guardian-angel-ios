# Guardian Angel (iOS)

Native SwiftUI client for [Guardian Angel](https://github.com/jstudz69/guardian-angel). The Expo/web app in that repo stays the product spec; this app is the iOS implementation of the same flows against the same Express API and Supabase backend.

## Open both repos in Cursor

From Finder or Cursor: **File → Open Workspace from File…** and choose `GuardianAngel.code-workspace` in this folder. That loads the web/API repo and this iOS repo in one window.

Or: open this folder, then **File → Add Folder to Workspace…** and add `../guardian-angel`.

## Run

1. In the web repo: `npm run server` (API on port 3001).
2. Open `GuardianAngel.xcodeproj` in Xcode (regenerate with `xcodegen generate` if you edit `project.yml`).
3. Set your **Team** under Signing & Capabilities.
4. Run on the iOS Simulator. The simulator talks to `http://127.0.0.1:3001`.

On a physical iPhone, set `AppConfig.apiBaseURL` to your Mac’s LAN IP (for example `http://192.168.1.20:3001`) and confirm the phone and Mac are on the same Wi‑Fi.

## What’s in this scaffold

- Night Instrument palette (same colors as the web app)
- Same primary tabs: Home, Money, Habits, Food, Health, Journal, Cal
- Profile + Ask Guardian entry points
- API health check on Home (`GET /api/health`)
- Sign-in screen matching the web auth flow (Supabase wiring is next)

See [FEATURES.md](FEATURES.md) for screen-by-screen parity with the Expo app.

## Bundle ID

`com.guardianangel.ios` so this can ship beside the Expo app (`com.guardianangel.app`) while both exist.
