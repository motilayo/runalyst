# website

`website/` is the zero-build static marketing site and privacy policy for `runalyst.ca`, deployed via GitHub Pages (`.github/workflows/deploy-pages.yml`) or Cloudflare Pages (`DEPLOYMENT.md`). It explicitly does **not** contain any Swift/iOS application code, server-side backend, analytics trackers, or media-generation scripts (assets here are produced by `../scripts/README.md`).

## Architecture & Data Flow

```text
../scripts/generate_app_store_screenshots.py  ---> assets/images/01..07_*.png
../scripts/encode_app_previews.py             ---> assets/videos/app_tour_web.mp4
../scripts/generate_promo_video.py            ---> assets/videos/promo_landscape.mp4
../scripts/generate_ipad_promo_video.py       ---> assets/videos/promo_ipad_landscape.mp4
  |
  v
website/ (Static HTML / CSS / Vanilla JS)
  |-- index.html <---> styles.css + app.js (Showcase tabs, video autoplay, drawer, ScrollSpy)
  |-- privacy.html <---> styles.css + app.js (Zero-cloud privacy manifesto)
  |
  +---> GitHub Pages (.github/workflows/deploy-pages.yml; CNAME + .nojekyll)
  +---> Cloudflare Pages (output dir: website/; _headers)
```

- Repository overview: [`../README.md`](../README.md)
- Upstream asset generators: [`../scripts/README.md`](../scripts/README.md) · [`../Media/README.md`](../Media/README.md)

## Module / File Map

### Pages, Styles, Scripts & Hosting Config (`website/`)

| File | Entry Points / Key Symbols | Responsibility |
| :--- | :--- | :--- |
| [`index.html`](index.html) | `#hero`, `#features`, `#showcase`, `#engineering`, `#download` | Main landing page (`v3.0.0` hero badge, `app_tour_web.mp4` iPhone showcase, 7-tab gallery, biomechanics illustrations, App Store CTA). |
| [`privacy.html`](privacy.html) | `.privacy-content` | Standalone zero-cloud, HealthKit-only privacy policy page (`https://runalyst.ca/privacy.html`). |
| [`styles.css`](styles.css) | `:root` palette tokens, responsive breakpoints | Warm off-white & pastel design system (`#fafaf8`, `Plus Jakarta Sans`, `JetBrains Mono`, no purple/blue hues). |
| [`app.js`](app.js) | `initScreenshotShowcase`, `initVideoPlayback`, `initMobileMenu`, `initScrollAnimations`, `initScrollSpy` | Vanilla JS powering the 7-tab screenshot switcher (`cardData`), autoplay fallback, mobile nav drawer, and `IntersectionObserver` animations/scrollspy. |
| [`DEPLOYMENT.md`](DEPLOYMENT.md) | GitHub Pages & Cloudflare Pages setup | Step-by-step DNS (`runalyst.ca` A/CNAME records) and Cloudflare Pages zero-config deployment instructions. |
| [`CNAME`](CNAME) | `runalyst.ca` | Custom domain declaration for GitHub Pages. |
| [`_headers`](_headers) | Cloudflare Pages header rules | Sets `X-Frame-Options`, `X-Content-Type-Options`, `Referrer-Policy`, 1-year `immutable` cache on `/assets/{images,videos}/*`, and 7-day cache on CSS/JS. |
| [`.nojekyll`](.nojekyll) | `# Disables Jekyll processing...` | Prevents GitHub Pages from stripping/ignoring paths with Jekyll. |
| [`favicon.png`](favicon.png) | PNG favicon | Site browser tab icon referenced by both `index.html` and `privacy.html`. |

### Images & Videos (`website/assets/`)

| Path | Count / Items | Responsibility |
| :--- | :--- | :--- |
| `assets/images/` | 7 showcase cards (`01_Intelligent_Biometrics.png` – `07_HealthKit_Privacy.png`), `app_icon.png`, `og_preview.png`, `good_stride_illustration.png`, `overstride_illustration.png` | 11 static PNGs for Open Graph metadata, brand icon, 7 interactive feature tabs, and stride kinematic illustrations. |
| `assets/videos/` | `app_tour_web.mp4`, `promo_landscape.mp4`, `promo_ipad_landscape.mp4` | 3 H.264 MP4s populated by `../scripts/encode_app_previews.py` and `../scripts/generate_*promo_video.py`. |

## Key Invariants & Contracts

- **Zero-Build Static Bundle**: No bundler, package manager, or template compiler is required; all asset URLs in `index.html`, `privacy.html`, and `app.js` resolve relative to `website/`.
- **Cache-Busting Query Strings**: `index.html`, `privacy.html`, and `app.js` append `?v=2.8.0` to `styles.css`, showcase PNGs, and `app_tour_web.mp4` to bust Cloudflare/GitHub CDN caches (`_headers` sets 1-year `immutable` caching on `/assets/images/*` and `/assets/videos/*`).
- **Privacy & Tracking Parity**: Neither HTML page loads analytics or third-party tracking scripts; only Google Fonts (`Plus Jakarta Sans`, `JetBrains Mono`) are imported in `styles.css`.
- **Auto-Deploy Trigger**: Pushing changes under `website/**` to `main` triggers `.github/workflows/deploy-pages.yml` automatically.

## Verification & Gotchas

Preview the site locally over HTTP (required for clean video/path testing):

```bash
python3 -m http.server 8080 --directory website
```

Gotchas:
- **Unreferenced promo videos in `assets/videos/`**: `promo_landscape.mp4` and `promo_ipad_landscape.mp4` are generated into `website/assets/videos/` by `scripts/generate_promo_video.py` and `scripts/generate_ipad_promo_video.py`, but only `app_tour_web.mp4` is currently referenced by `index.html`.
- **Cache-busting & copy sync**: Updating `assets/images/01..07_*.png` or `app_tour_web.mp4` via `scripts/` without bumping `?v=2.8.0` in `index.html`, `privacy.html`, and `app.js` can leave returning visitors on stale 1-year `immutable` cached media (`?v=2.8.0` query strings remain intentionally intact for current asset URLs). Note `index.html` now reflects `v3.0.0`, `Requires iOS 26.0 or later`, and `RunalystWatch` companion app copy, while `app.js` showcase card copy still mentions `"Apple Watch WorkoutKit export"`.
