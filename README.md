# Nimexx

Nimexx (`id.nimexx.app`) is an Android and Web anime streaming client built with Flutter, using [YLnime-API](https://github.com/Renohidayat/YLnime-API) for catalog and stream data and Firebase for authentication, sync, watch party rooms, and push notifications.

## Capabilities

**Playback and player controls**
The integrated player wraps `video_player` and `chewie` with resolution switching (`360p`, `480p`, `720p`, `1080p`), data-saver selection, automatic failover across stream mirrors, PiP support, and an offline MP4 download manager. In fullscreen mode, vertical gestures and quick sliders control screen brightness and media volume alongside screen lock.

**Opening and ending detection**
`IntroSkipService` and `Mp4IntroDetector` resolve opening and ending segments through AniSkip, Anime-Skip (with season verification), and cross-episode MP4 `moov` byte-range correlation. When playback enters a detected opening or ending interval, a floating `Lewati Intro` or `Lewati Outro` button appears in both inline and fullscreen views without skipping automatically.

**Watch party, voice, and casting**
Viewers can create or join synchronized Watch Party rooms with live Firestore chat and P2P WebRTC audio rooms (`flutter_webrtc`), post timestamped Danmaku comments, or relay playback to external browsers and DLNA/Chromecast devices on the local network (`dart_cast`).

**Discovery, library sync, and security**
The app includes home banners, AniList seasonal matching, `Baru Tamat` finished-series aggregation, release schedule tracking with an Android home widget, Watchlist folders, local Hive caching paired with Firestore history sync, FCM topic notifications, biometric/PIN app lock, and a role-gated admin suite in `lib/admin/`.

## Tech stack

| Layer | Implementation |
| --- | --- |
| Framework | Flutter (`sdk: >=3.7.2 <4.0.0`), Material 3 (Obsidian Cinema theme in `DESIGN.md`) |
| Backend API | YLnime REST API (`https://ylnime-api.vercel.app/api/v1` default) |
| Cloud services | Firebase Auth (Google Sign-In), Cloud Firestore, Cloud Messaging, Remote Config |
| Local storage | Hive (`hive`, `hive_flutter`) |
| Media & RTC | `chewie`, `video_player`, `flutter_webrtc`, `dart_cast`, `qr_flutter` |

## Repository layout

- `lib/pages/` - Main navigation tabs, anime detail, episode player screen, discovery, watchlist, history, and profile views
- `lib/widgets/` - Reusable Obsidian Cinema cards, video player shell, watch party chat drawer, danmaku, and reward cards
- `lib/service/` - API client, intro/MP4 detector, cast relay, local video proxy, downloads, notifications, and WebRTC signaling
- `lib/admin/` - Admin studio modules for comments, remote config gates, user moderation, and analytics (`fl_chart`)
- `lib/model/` - Data models for anime catalog, episodes, schedules, search, and history
- `lib/theme/` - Color tokens and Material dark theme configuration
- `android/` - Native Android host, brightness/volume/permission channels, and release schedule widget
- `test/` - Unit and widget tests covering player overlays, MP4 box-walking, API parsing, and security guards

## Local setup and build

Prerequisites: Flutter SDK (`>=3.7.2`), Android SDK for APK builds, Firebase project config (`android/app/google-services.json`), and a release keystore if building signed APKs.

1. Install dependencies:

   ```bash
   flutter pub get
   ```

2. Configure release signing (do not commit keystore or credentials):

   ```bash
   cp android/key.properties.example android/key.properties
   ```

   Edit `android/key.properties` to point `storeFile` to your `.jks` keystore inside `android/app/` along with its credentials. Without `android/key.properties`, release builds fall back to debug signing as configured in `android/app/build.gradle.kts`.

3. Run static analysis and tests:

   ```bash
   flutter analyze
   flutter test
   ```

4. Build release APK (split ARM64):

   ```bash
   flutter build apk --release --target-platform android-arm64 --split-per-abi
   ```

## Workflow

Repository branch, commit, and pull request conventions are documented in `aturan.md`. Visual tokens and palette contrast constraints are documented in `DESIGN.md`.
