# Changelog

## v2 (unreleased)

Work on branch `feat/cloudns-v2` (PR #9). Not yet tested on a device or against a real Cloudflare account.

### Refined native UI, theme colors and icons
- Theme color is applied once at the root and read from one place; 102 files no longer hard-code blue/orange. Status colors (green OK, orange attention, red error, gray off) are fixed and do not follow the theme.
- The 9 preset theme colors were adjusted for contrast (text on the light grouped background #F2F2F7 and on the dark card #2C2C2E is now >= 4.5:1). Custom colors are adjusted automatically and the picker says so; text on filled buttons switches between white and black.

  | Preset | Before light (vs #F2F2F7) | After light (vs #F2F2F7) | After dark (vs #2C2C2E) |
  |---|---|---|---|
  | Orange | #E0660A 3.46:1 | #B35004 4.63:1 | #F57F1F 5.27:1 |
  | Blue | #007AFF 4.02:1 | #0169DE 4.62:1 | #4095FE 4.61:1 |
  | Green | #34C759 2.22:1 | #017F2E 4.62:1 | #30D158 6.89:1 |
  | Purple | #AF52DE 4.13:1 | #9F40CC 4.61:1 | #CB67FE 4.59:1 |
  | Indigo | #5856D6 5.65:1 | #5856D6 5.06:1 | #8289FF 4.63:1 |
  | Teal | #30B0C7 2.57:1 | #06788A 4.63:1 | #40C8E0 7.01:1 |
  | Mint | #00C7BE 2.12:1 | #067A75 4.65:1 | #63E6E2 9.26:1 |
  | Pink | #FF2D55 3.65:1 | #DA0440 4.62:1 | #FF5B72 4.64:1 |
  | Red | #FF3B30 3.55:1 | #DD0309 4.6:1 | #FF5E50 4.62:1 |

- Feature icons use one Settings-style component: a solid tile with a white symbol, continuous corners, scaled with Dynamic Type, identical on iPhone and iPad. Tile colors are fixed per feature category in `Core/UI/AppSymbol.swift` and never follow the theme. White symbol contrast (WCAG 1.4.11, >= 3:1):

  | Category | Light | Dark |
  |---|---|---|
  | DNS / network (blue) | #007AFF 4.02:1 | #0A84FF 3.65:1 |
  | Security (red) | #FF3B30 3.55:1 | #FF453A 3.41:1 |
  | Performance / cache (orange, deepened) | #D9620A 3.68:1 | #E0670A 3.43:1 |
  | Storage (purple) | #AF52DE 4.13:1 | #BF5AF2 3.52:1 |
  | Certificates / SSL (green, deepened) | #248A3D 4.40:1 | #2B9A47 3.61:1 |
  | Workers / developer (indigo) | #5856D6 5.65:1 | #5E5CE6 5.06:1 |
  | Tools / settings (gray) | #7D7D82 4.10:1 | #808086 3.93:1 |

  Before, white on system orange/green/teal/yellow tiles was only 1.4-2.6:1; yellow and cyan are no longer used.
- One symbol per meaning (delete, add, refresh, rollback, purge, tools) from the same table; symbols missing on iOS 16 were replaced and a unit test checks every symbol name in the source.
- The iOS 26 tab bar no longer shrinks on scroll (it covered list content); duplicate "Cloudns" title removed from the iPad sidebar; avatar colors are stable across launches.
- Plan fixes from live-account tests: Free rate limiting (Block, 10 s), ban duration must be 0 or >= period, SRV service/protocol in the record name, more plan error codes, DNS tags and proxied TTL disabled where Cloudflare ignores them, all-or-nothing bulk delete explained, regex needs Business; R2 CORS / Snippets empty states, Smart Tiered Cache endpoint, unreadable settings shown as unknown (not "off"), TLS 1.3 0-RTT ("zrt").

### Plans
- Each domain's Cloudflare plan is read from the zone subscription; when it cannot be determined the app shows "Unknown" and blocks nothing (previously fell back to Free).
- Settings Cloudflare marks as not editable are disabled with the reason; plan badges replace hard-coded PRO/FREE/ADD-ON labels; rule lists show usage against plan quotas; rate-limit periods, WAF actions, IP Access targets and cache TTL options follow the plan.
- Plan-related API errors are explained, keep Cloudflare's original message and link to the upgrade page.

### New features
- Edit and reorder WAF custom, rate limiting, transform, cache and redirect rules.
- Managed WAF rulesets with ruleset-level overrides.
- Notification policies: create, edit, enable/disable.
- Multiple Cloudflare accounts: one switcher shared by every account-level screen; domain list filtered by the selected account.
- Origin, configuration, compression and custom error rules; R2 buckets; registrar; members; health checks; client-side security (Page Shield).
- Editing for IP Access rules, Email Routing rules, Gateway rules and more.
- Re-run the activation check on pending domains.
- Bulk redirects show whether each list is actually in use and can enable/disable it.
- Structured DNS record forms (TLSA, SMIMEA, SSHFP, DS, CERT, DNSKEY, NAPTR, URI); record type is read-only when editing.
- Dashboard "Needs Attention": open Cloudflare incidents, certificate problems or expiry within 14 days, failed Pages deployments, pending and paused domains, Development Mode left on.
- Domain page quick actions (purge everything, Development Mode, Under Attack, pause) and settings search.

### Design
- "Developer" tab renamed "Platform" and regrouped by product area; audit logs moved there.
- Dashboard cards load and fail independently; no fake zeros.
- Accessibility labels for icon-only buttons; small buttons have at least 44 pt touch targets.
- Tab bar minimizes on scroll on iOS 26.

### Widgets
- Domain widget shows when the data was updated and dims it after an hour; domain picker on iOS 17 and later (existing widgets keep working); timeline every 15 minutes instead of a 5-second retry loop.

### Languages
- The app follows the system per-app language setting; the in-app language picker now opens Settings.
- Error messages, DNS presets and other hard-coded English text are localized; all strings cover 12 languages.

### Fixes and removals
- Tunnel connectors use the current `cfd_tunnel/{id}/connections` endpoint.
- Removed deprecated Brotli and Server-side Excludes toggles and the deprecated bulk zone settings call.
- KV and tunnel screens no longer use a placeholder account id.
- Removed unused models and dead code.

### Engineering
- GitHub Actions CI: SwiftLint (any violation fails), unsigned Release build packaged as IPA, unit tests, and iPhone/iPad light/dark screenshots in a Debug-only demo mode.
- SwiftLint violations: 0.
- More unit tests for plans, rule editing, accounts, dashboard attention and quick actions.
