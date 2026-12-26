# Cloudns

**English** | [简体中文](README_zh.md)

Cloudns is a native iOS client for managing your Cloudflare account: domains and DNS, security and rules, Workers, Pages and storage, plus a set of network tools. It talks directly to the official Cloudflare API from your device; there is no server in between.

> Cloudns is a third-party app and is not affiliated with or endorsed by Cloudflare.

---

## Features

### Dashboard
- Account overview: domains, compute, storage and tunnels, each card loading and failing on its own.
- **Needs Attention**: open Cloudflare incidents, certificates that expired, failed or expire within 14 days, failed Pages deployments, domains waiting for nameserver changes, paused domains and domains left in Development Mode.
- Account switcher when your login can reach more than one Cloudflare account.

### Domains
- Domain page with **quick actions** (purge everything, Development Mode, Under Attack Mode, pause Cloudflare) and a **search box** for every setting.
- DNS records, including the structured types (SRV, TLSA, SMIMEA, SSHFP, DS, CERT, DNSKEY, NAPTR, URI), DNSSEC, DNS settings, import/export.
- SSL/TLS overview and edge certificates; speed, caching, network and Scrape Shield settings; health checks; load balancing; Email Routing.
- Re-run the activation check on pending domains.

### Security & Rules
- WAF custom rules, managed rulesets with overrides, rate limiting, IP Access rules, client-side security (Page Shield).
- Transform, cache, redirect, origin, configuration, compression and custom error rules; Snippets; bulk redirects.
- Edit and reorder rules in place.

### Platform
- Compute & apps: Workers (code, routes, cron triggers, live tail), Pages (deployments, rollback, domains, build settings), Durable Objects, Queues, Hyperdrive.
- Storage & databases: KV, R2, D1.
- AI: Workers AI and AI Gateway.
- Zero Trust & security: tunnels, Access, Gateway, Turnstile.
- Rules & notifications: notification policies (create, edit, enable/disable).
- Account: registrar, members, audit logs.

### Tools
DNS lookup and propagation (DoH), Whois/RDAP, IP lookup, HTTP header and TLS certificate inspection, Cloudflare IP ranges, edge trace and latency, CIDR calculator.

### Widgets
Domain analytics (pick a domain on iOS 17 and later, shows how old the data is and dims it after an hour), Workers, Pages, Cloudflare status and quick actions.

---

## Plans

Cloudns follows the **Cloudflare plan of each domain** (Free, Pro, Business, Enterprise). It is not an in-app purchase; the app itself is free.

- The plan is read from the zone's subscription. When it cannot be determined the app shows "Unknown" and does not block anything.
- Settings Cloudflare marks as not editable are disabled with the reason; features that need a higher plan show a badge such as "Requires Pro"; rule lists show usage against the plan's quota.
- Plan limits come from Cloudflare's public documentation; anything the documentation does not state is not blocked.

---

## Privacy

- Sign in with your Cloudflare account email and Global API Key. The key is stored only in the device Keychain ("this device only") and is sent only to `api.cloudflare.com`.
- No analytics, advertising or crash-reporting SDKs. Some tools contact the public services they are built on (for example DoH resolvers or IP lookup services) with the value you enter.

---

## Languages

Arabic, Chinese (Simplified and Traditional), English, French, German, Italian, Japanese, Korean, Portuguese (Brazil), Russian and Spanish. The app follows the language you choose for it in the system Settings app.

---

## Requirements & Tech

- iOS 16.0 or later (iPhone and iPad). Some features need newer versions: widget domain picker on iOS 17, tab bar minimizing on iOS 26.
- Swift with SwiftUI, `async/await` and `@MainActor` view models; Swift 5 language mode with complete strict concurrency checking.
- Built with Xcode 26.

---

## Building

1. Clone the repository and open `Cloudns.xcodeproj` in Xcode 26.
2. Select the `Cloudns` scheme and a simulator or device, then run.
3. To run on a device, set your own team and bundle identifier; the widget extension and the app share an App Group (`group.com.lbyan.Cloudns`), so change it in both targets' entitlements if you use your own.

### Continuous integration
`.github/workflows/ci.yml` runs on GitHub's macOS runners:
- SwiftLint with the repository's `.swiftlint.yml` (any violation fails the build);
- an unsigned Release build packaged as `Cloudns-v2-unsigned.ipa`;
- unit tests (`CloudnsTests`) on an iPhone simulator;
- screenshots (`CloudnsUITests/ScreenshotTests`) on iPhone and iPad, light and dark, in Simplified Chinese, using a Debug-only demo mode with sample data.

---

## License

MIT, see [LICENSE](LICENSE).
