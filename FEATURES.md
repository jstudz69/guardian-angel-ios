# Feature parity — web ↔ iOS

Keep this list honest. The Expo app in `guardian-angel` is the source of truth for behavior. Check a box only when the iOS screen does the same job against the same API.

| Area | Web (Expo) | iOS | Status |
|------|------------|-----|--------|
| Shell / tabs | `components/night/NightChrome.tsx` | `Navigation/` | Scaffold |
| Sign in / sign up | `app/login.tsx` | `Features/Auth/LoginView.swift` | UI only |
| Home | `app/(tabs)/index.tsx` | `Features/Home/` | Scaffold + API ping |
| Finance | `app/(tabs)/finance.tsx` | `Features/Finance/` | Placeholder |
| Habits | `app/(tabs)/behavior.tsx` | `Features/Habits/` | Placeholder |
| Food | `app/(tabs)/food.tsx` | `Features/Food/` | Placeholder |
| Health | `app/(tabs)/health.tsx` | `Features/Health/` | Placeholder |
| Journal | `app/(tabs)/journal.tsx` | `Features/Journal/` | Placeholder |
| Calendar | `app/(tabs)/calendar.tsx` | `Features/Calendar/` | Placeholder |
| Profile | `app/(tabs)/profile.tsx` | `Features/Profile/` | Placeholder |
| Assist | `app/(tabs)/assistant.tsx` | Ask Guardian button | Placeholder |
| Auth | Supabase (`lib/supabase.ts`) | — | Not started |
| API | Express `server/index.ts` | `Networking/APIClient.swift` | Health only |

## Shared contract (do not fork)

- Auth: Supabase session, `Authorization: Bearer` on Express routes
- Auth config: `GET /api/auth-config`
- Food, wellness, agent, budget, Plaid, Google Calendar, health metrics: same `/api/...` paths as the web client
- Empty, error, and loading states should match the web copy where it is user-facing
