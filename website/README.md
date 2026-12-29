# ShowMac website

Free, MIT-licensed native Mac monitoring. The bilingual homepage opens on the native monitoring dashboard. Beginning with version 1.18.35, build the site on macOS so the installer check can verify Developer ID, the stapled notarization ticket and Gatekeeper before publishing. Version 1.18.39 updates the cleanup guide, sensor history details and bilingual gallery. Version 1.18.38 adds hourly sensor history and fan speed readback. Version 1.18.37 shows drag previews and Mac Management. The 1.18.36 gallery shows the new neutral backgrounds, pink controls and metric colors. Version 1.18.34 shows the seven sidebar destinations, Token comparisons, live power and customizable widget previews. Open the widget editor screenshot from the Menu Bar & Widgets section. Version 1.18.33 adds the menu bar and widget editor at `?view=display` and the hardware overview at `?view=device`. The Token usage report remains available at `?view=tokens`. The gallery follows the site theme and keeps the selected view across language switches. Add `?view=network` to a localized URL for a direct link to the network view. Version 1.18.32 adds the Maintenance report and Storage map through `?view=care` and `?view=space`. Click a screenshot to enlarge it and press Escape to close. The website provides the full desktop download and invites visitors to [Star or contribute on GitHub](https://github.com/Jack4A/ShowMac). No payment, license activation, external fonts or third-party analytics scripts are used. A small first-party counter displays cumulative website page views and download starts.

Production: https://show-mac.cc/ · English `/en/` · Chinese `/zh/`.

## Build and preview

```sh
# Download the public release assets into a fresh local directory first.
tag="$(gh release view --repo Jack4A/ShowMac --json tagName --jq .tagName)"
gh release download "$tag" --repo Jack4A/ShowMac --dir "build/site-release-$tag"
python3 website/scripts/build.py --releases "build/site-release-$tag" --screenshots "docs/screenshots/$tag"
python3 -m http.server 8714 --bind 127.0.0.1 --directory website/dist
```

Use the latest public release for downloads. To review the 1.18.39 gallery before publishing, pass `--preview-screenshots docs/screenshots/v1.18.39` with the previous verified release. A site-only deployment must not advertise an unpublished app in download metadata or replace verified archives with local builds. Update `docs/releases/`, the paired language guides and screenshot capture records when app behavior changes. Preview captures require the explicit `--preview-screenshots` argument and documented provenance; `release.json` records screenshot and public app versions separately.

The builder verifies both architecture archives, source commit, minimum macOS versions and checksums before copying downloads unchanged. Without an explicit preview argument it selects documented captures no newer than the download. All gallery pages now follow the selected light/dark appearance, including Allowances and Settings; English and Chinese use their own captures. Product and curve previews are labeled example data and do not control hardware.

The static preview cannot write statistics. To exercise the Pages worker and an isolated local D1 database, use `wrangler d1 execute STATS_DB --local --file cloudflare/migrations/0001_statistics.sql` and `wrangler pages dev --port 8723 --binding STATS_ENV=local` from `website/`. Preview hostnames never write production counters.

## Cloudflare Pages

For a routine deployment, use the existing database binding and request only account:read and pages:write. The D1 schema already exists on the production project. The tested command-line deployment uses Cloudflare's official Wrangler (Node.js 22):

```sh
npm exec --yes --package=wrangler@4.157.0 -- wrangler login --device --browser=false --scopes account:read pages:write
CLOUDFLARE_ACCOUNT_ID=9f875f08a4d5c8cf10a7b4da593e7710 npm exec --yes --package=wrangler@4.157.0 -- wrangler pages deploy --cwd website --project-name showmac --branch main --no-bundle
npm exec --yes --package=wrangler@4.157.0 -- wrangler logout
```

The production branch is `main`. OAuth requires account consent and includes background access; use the two listed scopes and log out after deployment. Keep credentials outside Git. Wrangler's local `.wrangler/` cache and the generated site are ignored. The checked-in Wrangler configuration preserves the existing Pages project settings and binds its dedicated statistics database. The schema is idempotent: reapplying it and redeploying never reset counts or their start date. Do not recreate the production database for a normal deployment. Verify the custom domain's statistics API, `release.json`, both download checksums, language selection and legacy purchase redirects after deployment.

Deploy the contents of `website/dist/` with the Wrangler configuration and its D1 binding to the existing `showmac` Pages project. Root and www are bound to show-mac.cc; www redirects to the root. The worker uses Cloudflare location (CN/HK/MO/TW → Chinese, other known locations → English), with browser language fallback. An explicit language URL or manual language cookie takes priority. Preferences are stored locally.

Old purchase/checkout URLs redirect to the open-source section, and the former billing API returns 410. No payment configuration is required. Before deploying, run:

```sh
node --check website/stats.js
node --test website/tests/*.test.mjs
python3 -m unittest discover -s website/tests -p '*_test.py'
```

## Statistics

`GET /api/stats` returns public totals, the counter's `startedAt` date, page counts for each of the six English/Chinese home/support/privacy pages, and downloads by `arm64` / `x86_64`. Refreshes count as new page views; a back-forward cache restoration also counts. Root language redirects, static assets and hash changes do not count. There is no historical backfill or unique-visitor metric.

`stats.js` posts one random event ID and an allowlisted path to `POST /api/stats/pageview` when a localized page becomes visible. `GET /download/arm64` and `/download/x86_64` record a download start and immediately redirect to the existing verified ZIP. Links retain the release filename. HEAD requests, direct `/downloads/` archive links and GitHub downloads do not increment this counter. Statistics failures never block a download.

Known bots, prefetches, DNT and Global Privacy Control are excluded. Counters are anonymous aggregates: no IP, user agent, referrer, query string, visitor identifier or app sensor data is stored in D1. Random per-event IDs are kept for seven days to deduplicate retries, then cleared on later inserts; totals remain. A SQLite trigger increments totals atomically only for new IDs. The API is intended for approximate public usage counts, not billing or fraud-resistant auditing. If D1 is unavailable, the website shows unavailable statistics rather than fabricated zeroes. See the localized privacy policy for provider delivery/security metadata.

Legacy Nginx configurations remain under `website/deploy/` for the previous hosting setup. Production uses Cloudflare and does not fetch the former origin.
