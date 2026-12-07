# Design System: Nimexx (Obsidian Cinema)

## 1. Visual Theme & Atmosphere
- **Vibe:** Obsidian Cinema. A modern dark-first anime streaming interface inspired by Netflix and contemporary streaming platforms. Deep slate-obsidian surfaces replace stark pure black (`#000000`) to reduce eye strain, create clear elevation layers, and keep anime key visuals and posters as the focal point.
- **Dials:** Variance 5 (balanced media rails + crisp detail hero), Motion 5 (purposeful 180-340ms transitions), Density 5 (comfortable mobile browse & touch spacing).
- **Signature Element:** Layered obsidian surfaces (`#0B0D13` -> `#131620` -> `#1B202E`) paired with hairline frosted borders, **Cinema Crimson** (`#D93829` / `#E54B3C`) vertical `4dp` section-title left bars with uppercase condensed `Oswald` headings (`| ON-GOING ANIME`, `| ANIME LIST`, `| DAFTAR EPISODE`), and interactive accents matching the `nimexx_splash.mp4` monogram identity.

## 2. Color Palette & Roles (WCAG AA Verified)
- **Obsidian Canvas** (`#0B0D13`) — Primary scaffold background across all pages (no `#000000` canvas).
- **Elevated Surface** (`#131620`) — AppBars, poster card containers, list rows, info panels.
- **Interactive Surface** (`#1B202E`) — Search fields, active filter chips, bottom sheets, dialogs.
- **Cinema Crimson** (`#D93829`) — Primary CTA button fill (`#FFFFFF` text, 4.62:1 contrast).
- **Crimson Bright** (`#E54B3C`) — Active navigation pills, progress indicators, interactive icons, focused outlines (5.00:1 on `#0B0D13`, 4.64:1 on `#131620`).
- **Crisp Off-White** (`#F4F5F7`) — Primary headings and body text (17.80:1 on `#0B0D13`).
- **Cool Slate** (`#A6ADBB`) — Secondary labels, synopses, subtitles (8.62:1 on `#0B0D13`).
- **Muted Slate** (`#8C95A6`) — Metadata, timestamps, tertiary captions (5.99:1 on `#131620`).
- **Semantic Status:** Emerald (`#34D399`), Amber (`#FBBF24`), Coral (`#F87171`), Sky (`#60A5FA`).

## 3. Typography Rules
- **Display & Headings:** `Outfit` (tight tracking on display sizes, weight hierarchy 600-800; bold `Oswald` retained optionally on Home cinematic hero titles for continuity).
- **Body & UI Controls:** `Plus Jakarta Sans` (minimum 13-14sp body copy, `tabularFigures` on episode counts, durations, and rankings).
- **Anti-patterns:** No `Inter`, no generic emojis as UI icons, no em dashes (`—`) in UI copy.

## 4. Spacing, Radius, Elevation & Motion
- **Spacing scale:** 4 / 8 / 12 / 16 / 20 / 24 / 32 dp.
- **Radii:** `6dp` (micro badges), `8dp` (chips/rows), `12dp` (poster cards/inputs), `16dp` (panels/sheets), `20dp` (hero banners), `pill` (CTA buttons & bottom bar).
- **Elevation:** Flat-layered surfaces separated by `1px` hairline borders (`rgba(255, 255, 255, 0.08)`) and restrained ambient shadow (`rgba(0, 0, 0, 0.38)`).
- **Motion:** 180ms tactile press (`scale 0.97`), 260ms `easeOutCubic` page/tab transitions, 300ms subtle hero backdrop parallax, all respecting `MediaQuery.disableAnimations`.

## 5. Navigation & Page Flow
- **Primary 5-Tab Bottom Bar (Mobile):** `Beranda`, `Jelajah` (Ongoing / Completed / Jadwal / Genre & A-Z), `Cari`, `Koleksi` (Favorit & Riwayat), `Profil`.
- **Home Layout:** Preserves existing familiar sections (`_MobileHeader`, `HeroBanner`, `HomeRankBannerSwitcher`, `HomePersonalSection`, `GlobalChatPreview`, `OngoingAnimeSection`, `CompletedAnimeSection`), refined to Obsidian Cinema colors and shared components.
- **Resilience:** Every data page provides loading shimmer, informative empty state with CTA, and error state with retry (`44x44dp+` touch targets, `BottomBar` scroll clearance).
