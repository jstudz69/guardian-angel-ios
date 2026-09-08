# Feature parity

The iOS app talks to the same Railway API and Supabase account. Calendar is a Profile connection, not a tab.

| Area | Status |
|------|--------|
| Sign in / sign up | Supabase via Railway `/api/auth-config` |
| Home | Live signals from your account |
| Finance | Last 30 days, budgets, add transaction |
| Habits | My day check-off, add routines, goals |
| Food | Search + custom log + today list |
| Health | Summary + Apple Health sync |
| Journal | Mood + save to the same table |
| Calendar | Profile → Connections |
| Profile | Name, connections, sign out |
