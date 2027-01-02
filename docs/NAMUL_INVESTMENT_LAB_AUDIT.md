# NAMUL INVESTMENT LAB — Repository Audit & Replacement Plan

Audit date: 2027-01-02 (KST)  
Repository: `zzuni0421/namulgame`  
Default branch: `main`  
Audited base commit: `fdbb29512fc67664a3f6bbfa25f6f161e992f2de`  
Implementation branch: `feature/namul-investment-lab`

## 1. Existing investment implementation

### Entry point
- `index.html` links the investment card to `/game/html/stock.html`.
- The existing investment route is therefore preserved as the public URL; its implementation will be replaced in place.

### Main file
- `game/html/stock.html` (779 lines; approximately 38 KB).
- The page contains its own HTML, inline CSS, inline JavaScript, hardcoded stock catalog, trade modal, portfolio, trade history, and ranking display.
- There is no tracked investment-specific JavaScript or CSS file.

### Current behavior confirmed in source
- 30 hardcoded instruments spanning selected US companies, Korean companies, and two crypto assets.
- Every instrument begins with a hardcoded KRW-denominated number, even though the listed instruments are not all Korean-listed assets.
- A browser-side timer changes every instrument by a random value in approximately the -5% to +5% range every 3 seconds.
- The initial cash amount is hardcoded to KRW 1,000,000.
- Buy/sell operations directly mutate the in-memory `gameState` object in the browser.
- Portfolio holdings, cost basis, individual trade details, and recent trade history are held only in browser memory. No Supabase call, API request, localStorage write, or cloud-save call exists in this page.
- The visible trade history is truncated to the latest 15 entries.
- The ranking panel includes hardcoded example users and percentages rather than database-backed competition results.
- No market/limit order distinction, pending-order lifecycle, commission, FX, dividends, or durable realized-P/L ledger exists.

### Important consequence for migration
The checked-in implementation does not persist investment accounts, positions, or trades. A user's in-memory state disappears when the page is reloaded or closed. The tracked repository contains no investment-specific SQL table or RPC to migrate.

This does **not** prove that no one manually created an untracked table in the live Supabase project. That live database catalog is not accessible through this repository audit. Such tables must be inspected before any legacy table is dropped or altered.

## 2. Existing systems to preserve and reuse

### Authentication and profiles
- `game/js/account.js` creates the existing Supabase client and exposes:
  - `window.namulAccount.getClient()`
  - `window.namulAccount.getSession()`
  - `window.namulAccount.getProfile()`
  - `window.namulAccount.toast()`
- The page uses the existing Supabase Auth session and `public.profiles` nickname.
- The replacement must reuse this client/session; it must not create a second login or registration flow.

### Administrator authorization
- `supabase/namulgame-admin.sql` defines `public.namul_admins` and `public.namul_is_admin()`.
- Existing admin RPCs perform server-side `namul_is_admin()` checks.
- `game/js/admin.js` invokes those existing RPCs.
- New investment admin RPCs must call the same server-side authorization function. A client-side admin flag is not sufficient.

### Namul Coin and other game systems
- Existing Namul Coin logic is in the account/social/admin SQL and JavaScript.
- `namulgame-festival-2027.sql` includes `stock` as a `game_key` for festival mission/reward tracking. This is a game identifier, not an investment account or stock ledger.
- The replacement must not alter `profiles.namul_coins`, `namul_coin_ledger`, festival rewards, game saves, or unrelated game routes.

## 3. Tracked investment-related components

| Component | Finding | Replacement treatment |
|---|---|---|
| `game/html/stock.html` | Existing investment UI and all client-side logic | Replace in place; keep URL |
| `index.html` | Existing card routes to stock.html | Keep route; update card naming/copy only if needed |
| `game/js/account.js` | Existing Supabase auth and profile session | Reuse; do not replace |
| `game/js/admin.js` | Existing site admin console | Preserve; investment admin can be a separate panel/route protected by existing RPC authorization |
| `supabase/namulgame-account.sql` | Profiles and cloud saves | Preserve |
| `supabase/namulgame-admin.sql` | Existing admin roles and admin RPCs | Preserve and reuse `namul_is_admin()` |
| `supabase/namulgame-social.sql` | Namul Coin and social economy | Preserve |
| `supabase/namulgame-festival-2027.sql` | Festival points/rewards; accepts stock as a game key | Preserve |

No investment-specific table, view, trigger, or RPC was found in the tracked SQL files.

## 4. Target architecture

1. Keep `/game/html/stock.html` as the sole investment entry point and replace its contents with NAMUL INVESTMENT LAB.
2. Reuse the existing Supabase client and authenticated user from `window.namulAccount`.
3. Add investment-only SQL tables with a separate account namespace. All balances, positions, orders, and ledger entries remain separate from Namul Coins.
4. Route all money/position/order mutations through SECURITY DEFINER database RPCs that validate `auth.uid()`, ownership, available balances, asset state, quote freshness, idempotency keys, and administrator authority.
5. Use an append-only investment ledger as the audit source; keep current account/position rows as transactionally maintained projections.
6. Give each competition a distinct account with its own opening capital. Competition balances and positions must never share the user's personal account.
7. Provide a server-side Cloudflare Pages Function for public quote-provider access and controlled quote ingestion. Do not place a Supabase service-role key in browser code or Git.
8. Use free, keyless upstream market endpoints where available. Treat these as best-effort sources, label the provider and source timestamp, and show stale/unavailable status instead of fabricating a real quote. Simulated instruments run independently in the database.
9. Keep light/dark theme selection local to the investment UI and optimize layouts for desktop and mobile.

## 5. Database migration and safety plan

- Add new objects under a dedicated `namul_investment_*` namespace.
- Do not drop or rewrite existing tables as part of the first migration.
- Create the personal account idempotently with KRW 10,000,000 only when no personal account exists. Never reset an existing account balance.
- Since the checked-in legacy investment page has no durable server-side account data, there is no confirmed persistent legacy portfolio/ledger to import from source control.
- Before production activation, inspect the live Supabase `public` schema for untracked legacy investment objects and inspect `game_saves` for any manually stored legacy payloads. If any are found, write a dedicated, reviewable migration that copies them without deleting the source.
- Verify account count, cash balances, position quantities, and ledger totals before switching the production route.
- Keep rollback possible by retaining the old page in Git history and leaving any legacy database objects intact until post-deployment validation is complete.

## 6. Known blocker / verification boundary

The GitHub repository and tracked SQL files are readable, but the live Supabase database catalog and live user rows are not exposed by the GitHub connection. This audit therefore cannot certify whether a manually created, untracked investment table exists in production. The implementation must be additive and must not attempt destructive cleanup based only on repository contents.

## 7. Implementation sequence

1. Add the isolated investment schema, indexes, RLS policies, and transaction/admin RPCs.
2. Add a responsive light/dark NAMUL INVESTMENT LAB UI at the existing stock route.
3. Add simulated-market updates and quote-source/freshness handling.
4. Add best-effort real quote ingestion through a server-side Pages Function; real instruments remain unavailable for trading when their stored quote is missing or stale.
5. Add market/limit orders, cancellation, fees, positions, P/L, dividends, FX, watchlist, and account statements.
6. Add daily/weekly/monthly/season competitions with isolated accounts and return-based rankings.
7. Add investment admin tools protected by the existing server-side admin role.
8. Run static checks and review all DB functions and migration assumptions before opening a PR. Do not deploy or merge to `main` until the live Supabase schema is checked and the migration is validated.


## 8. Market-data provider verification (2027-01-02)

- The Financial Services Commission's KRX stock-price API is listed as free, daily-updated market data under the Public Data Portal. Its stock-price data is not real-time: the portal says data for a reference business date is normally published after 13:00 on the next business day. It supports attribution-based reuse. This is a viable KOSPI/KOSDAQ end-of-day source, not an intraday feed.
- The KRX Data Marketplace currently announces that new API-key issuance stopped on 2026-12-24 and that the old KRX Open API service is scheduled to end on 2027-01-29. New work should therefore target the Public Data Portal rather than depend on newly issued KRX Marketplace keys.
- Binance documents unauthenticated public market-data endpoints, including ticker price and 24-hour ticker endpoints. These are suitable candidates for crypto quote ingestion, subject to Binance availability and terms.
- Twelve Data advertises 800 daily API credits and real-time US equity/ETF data on its free Basic tier, but its pricing page limits that tier to personal/internal use and says data must not be displayed to outside users. It is therefore not an acceptable default provider for a public NAMUL GAME screen.
- Alpha Vantage states that free stock API access is limited to 25 requests/day and that real-time or 15-minute-delayed US quotes are premium-only; its free quote endpoint defaults to end-of-day. It should not be represented as a free real-time US feed.
- Yahoo Finance's chart endpoint is undocumented/unofficial; it is not selected as the platform's default provider.
- Cloudflare Pages Functions support encrypted environment secrets. Any provider key or Supabase service-role key must be configured as a server-side Cloudflare secret and must never appear in Git or browser JavaScript.

### Provider decision

Use the official Public Data Portal for Korean stocks/KRX-listed ETFs where the relevant endpoint/license covers the instrument, Binance's documented public API for crypto, and a provider adapter for US stocks/global ETFs. Until a provider with suitable free public-display rights is configured for US markets, those instruments must visibly show quote unavailability or use clearly separated simulated alternatives; never synthesize a quote and label it real.

Sources checked:
- Public Data Portal, Financial Services Commission stock quote data: https://www.data.go.kr/data/15094808/openapi.do
- KRX Open API retirement notice: https://openapi.krx.co.kr/
- Binance public market-data endpoints: https://github.com/binance/binance-spot-api-docs/blob/master/faqs/market_data_only.md
- Twelve Data pricing/usage limits: https://twelvedata.com/pricing
- Alpha Vantage API key and rate-limit guidance: https://www.alphavantage.co/support/api-key/
- Cloudflare Pages Functions secrets: https://developers.cloudflare.com/pages/functions/bindings/


## 9. Implementation branch and files

Implementation branch: `feature/namul-investment-lab`

The following files have been added or replaced on this branch:

| Path | Change |
|---|---|
| `game/html/stock.html` | Replaced the old volatile stock-game UI in place. Existing URL is retained. |
| `assets/style/investment-lab.css` | New responsive professional UI, light/dark theme, mobile layout. |
| `game/js/investment-lab.js` | Existing Supabase session reuse, market, portfolios, orders, FX, competitions, hall of fame and admin UI. |
| `supabase/namul-investment-lab.sql` | New isolated schema, RLS, ledger, order RPCs, competition and admin RPCs. |
| `supabase/namul-investment-preflight.sql` | Read-only query to inspect possible untracked legacy Supabase objects before migration. |
| `functions/api/investment/quotes.js` | Authenticated Cloudflare Pages Function for server-side market quote ingestion. |
| `index.html` | Existing home card now advertises NAMUL INVESTMENT LAB and keeps the stock.html route. |

## 10. Deployment configuration

Before market ingestion can operate, configure Cloudflare Pages environment variables/secrets:

- `SUPABASE_URL`: existing Supabase project URL.
- `SUPABASE_ANON_KEY`: existing public anon key.
- `SUPABASE_SERVICE_ROLE_KEY`: existing service-role key, as a **server-only encrypted secret**. Never add it to Git, HTML or browser JavaScript.
- `DATA_GO_KR_SERVICE_KEY`: optional public-data-portal service key for Korean end-of-day prices.
- `DATA_GO_KR_ENDPOINT`: optional override if the public-data-portal endpoint needs to be changed.

No paid provider is required by this branch. The free public sources currently wired are the Financial Services Commission daily stock data endpoint, Binance's documented public spot-price endpoint, and Frankfurter's ECB reference FX rate. These sources have different update intervals, so their source timestamp is displayed and used for stale-quote checks.

US exchange equities and global ETFs are deliberately **not** assigned fake prices. Until a source with suitable public display and redistribution rights is configured, those real-market quote rows remain absent and trading on those instruments is blocked. The seeded independent NAMUL simulated market works separately.

## 11. Required production preflight and migration sequence

1. Open `supabase/namul-investment-preflight.sql` in the production Supabase SQL Editor and run it read-only.
2. Review the returned table names, columns, RPCs, policies, and game-save key names. Any untracked legacy investment object must be understood before proceeding.
3. Confirm the production project has the expected existing `profiles`, `game_saves`, `namul_coin_ledger`, and `namul_is_admin()` objects. Do not modify their definitions as part of this work.
4. After reviewing the preflight output, apply `supabase/namul-investment-lab.sql`.
5. Configure the Cloudflare Pages secrets above and deploy the feature branch to a preview environment.
6. Validate OAuth login, personal-account creation, new-account initial funding, paper trades, idempotency, limit order reservation/cancellation, FX, isolated competition accounts, administrator checks, and the Hall of Fame.
7. Compare the before/after database catalog and test balances. Keep all pre-existing investment-looking tables and save rows intact until any migration is explicitly validated.
8. Only then promote the preview to production.

## 12. Validation status and known limitations

- GitHub branch updates completed; the `main` branch was not modified.
- Static JavaScript parse check passed for `game/js/investment-lab.js`.
- Static JavaScript parse check passed for the Pages Function after normalizing its ESM export for the parser.
- A static check confirmed that every `$("...")` element reference in the investment client has a matching HTML ID.
- These checks are not a browser integration test or a PostgreSQL execution test. The SQL migration has **not** been applied to a Supabase database and no live account or order has been modified.
- No full Cloudflare Pages build/deploy test has been run.
- No live Supabase database catalog was accessible during the GitHub audit. Do not assume no manual legacy investment objects exist merely because none are tracked in Git.

## 13. Hardening pass (2027-01-02)

The implementation branch received a follow-up hardening pass after reviewing the complete SQL and client RPC calls:

- Administrator cash adjustments now support a caller-supplied idempotency UUID. The same key cannot credit/debit the same target user twice. The previous four-argument RPC signature remains as a compatibility wrapper; the updated UI calls the five-argument idempotent signature.
- Dividend events now have a unique idempotency key. Repeating the same keyed request returns the original event and does not distribute a second dividend. The old three-argument RPC remains as a compatibility wrapper; the updated UI calls the four-argument signature.
- A competition-end trigger releases every participant's pending buy cash reservation and sell-share reservation before the Hall of Fame snapshot is captured. This also covers competitions auto-ended by account/order RPC activity.
- Malformed KRX date values are rejected instead of being replaced with the current time, preventing an invalid source date from being presented as a fresh quote.
- Added supabase/namul-investment-postflight.sql, a read-only report for checking required objects, RLS, direct-write privileges, idempotency indexes, admin RPC access, and the competition settlement trigger after migration.

### Remaining verification boundary

The hardening changes are committed to feature/namul-investment-lab. They have **not** been executed against the production Supabase database. PostgreSQL execution, Supabase RPC/PostgREST overload resolution, live quote ingestion, browser behavior, and Cloudflare deployment remain unverified until a preview database/environment is available. Do not apply to production solely on the basis of static source review. Run the preflight first, apply the migration to a disposable/preview Supabase project, then run the postflight and end-to-end checks.
