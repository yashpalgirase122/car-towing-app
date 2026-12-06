# CAR TOWING APP — Android & iOS Mobile Release Guide

Single-codebase production Flutter project (`car_towing_flutter`) targeting **Android** (`com.cartowing.car_towing_flutter`) and **iOS** (`com.cartowing.carTowingFlutter`).

> **Important Platform Distinction:** An Android `.apk` or `.aab` **cannot** be installed or executed on an iPhone or iPad. iOS builds must be compiled on **macOS with Xcode** from the `ios/` project folder for TestFlight or App Store distribution.

---

## 1. Architecture & Live Updates (No Reinstall Required)

The mobile app connects directly to the live Supabase backend (`supabase/config.js` public Project URL + public publishable key only; zero `service_role` or Razorpay secrets in client code):

- **Dynamic Service Catalog (`public.services`)**: Customer booking options, descriptions, ETAs, and active toggles update dynamically from Supabase.
- **Dynamic Pricing & Remote Config (`public.service_pricing` & `public.platform_settings`)**: Vehicle category base fares, included km, extra-per-km rates, commission percentage, cash availability, and quote TTL load live from Supabase and update installed apps without reinstalling.
- **Real-Time Synchronization (`RealtimeSyncService` + Lifecycle/Polling Fallback)**: Subscribes to Supabase Realtime WebSocket (`postgres_changes` on `services`, `service_pricing`, `platform_settings`, `bookings`, `drivers`, `driver_earnings`) and syncs automatically on app resume and foreground intervals.
- **OTA Compliance**: Uses remote configuration and live database queries only — no unauthorized executable OTA code-push frameworks. Native code or plugin additions must ship through Google Play / Apple App Store updates.
- **Map, Service-Area & Native GPS**:
  - Native Android (`MainActivity.kt`) & iOS (`AppDelegate.swift`) MethodChannels handle foreground GPS permissions and persistent session storage (`SharedPreferences` / `UserDefaults`).
  - Interactive OpenStreetMap view (`OsmInteractiveMap`) renders **Mumbai City** and **Navi Mumbai** boundary polygons, blocks outside pickups (`Sorry! CAR TOWING APP currently provides pickup services only in Mumbai City and Navi Mumbai.`), and computes OSRM driving routes + Cash booking quotes via Supabase Edge Functions (`calculate-quote`, `confirm-cash-booking`).
- **Payments Status**: Razorpay checkout remains disabled in this mobile build as required (`onlineAvailable: false`); Cash bookings are supported when `cash_enabled = true` in `platform_settings`.

---

## 2. Android Release Build (APK & AAB)

### Release Signing
Signing configuration is wired in `android/app/build.gradle.kts` reading `android/key.properties` (excluded from Git via `.gitignore` along with `*.jks` and `*.keystore`).

For initial local testing, a keystore was generated at `android/app/upload-keystore.jks`. **Before publishing to Google Play**, replace `android/app/upload-keystore.jks` and `android/key.properties` with your permanent production upload keystore and store backups securely offline.

### Build Commands
Run inside `car_towing_flutter/`:

```powershell
# 1. Verify static analysis
flutter pub get --offline
flutter analyze --no-pub --no-fatal-infos

# 2. Build signed Android APK (direct sideload/device install)
flutter build apk --release --no-pub

# 3. Build signed Android App Bundle (Google Play Console upload)
flutter build appbundle --release --no-pub
```

**Expected Output Paths:**
- Release APK: `build/app/outputs/flutter-apk/app-release.apk`
- Play Store AAB: `build/app/outputs/bundle/release/app-release.aab`

**Current Workstation Prerequisite (Android):**
- Android NDK `28.2.13676358` is not currently installed in `C:\Users\Admin\AppData\Local\Android\sdk\ndk\`, and TLS proxy certificate validation (`UnknownIssuer`) on `dl.google.com` blocked automatic `sdkmanager` download during Gradle configuration.
- Once HTTPS access to `dl.google.com` (or installing **NDK (Side by side) 28.2.13676358** via Android Studio -> SDK Manager -> SDK Tools) is completed, re-run the two build commands above to produce `app-release.apk` and `app-release.aab`.

### Installing APK on Android Devices
1. Copy `build/app/outputs/flutter-apk/app-release.apk` to your Android phone or connect via USB debugging:
   ```powershell
   adb install build\app\outputs\flutter-apk\app-release.apk
   ```
2. Approve GPS location permission when prompted (Pickup boundary validation & Driver Online status).

---

## 3. iOS Build & TestFlight / App Store Distribution

The `ios/` Xcode project (`ios/Runner.xcworkspace`, `Info.plist` with `CFBundleDisplayName = CAR TOWING APP` and `NSLocationWhenInUseUsageDescription`, CoreLocation & UserDefaults handlers in `AppDelegate.swift`, branded `AppIcon.appiconset`, and Navy `LaunchScreen.storyboard`) is prepared and requires **macOS + Xcode** for compilation and signing.

### Build Steps on macOS
1. Copy or clone the repository onto a Mac with **Xcode** and **Flutter SDK** installed.
2. Open `car_towing_flutter/ios/Runner.xcworkspace` in Xcode.
3. Select the **Runner** target -> **Signing & Capabilities**:
   - Choose your **Apple Developer Team**.
   - Set a unique **Bundle Identifier** (e.g. `com.cartowing.app`).
   - Enable **Automatically manage signing**.
4. Build and archive for iOS:
   ```bash
   cd car_towing_flutter
   flutter pub get
   flutter build ipa --release
   ```
   Or in Xcode: select **Any iOS Device (arm64)** -> **Product > Archive** -> **Distribute App > TestFlight & App Store**.

---

## 4. GitHub Actions Cloud Builds (Android APK + iOS macOS Runner)

A ready-to-run workflow is included at `../.github/workflows/build-mobile.yml`:

### Priority 1 — Android Release APK (`ubuntu-latest`)
1. Initialize Git using Flutter's bundled Git (if Git is not on PATH) and push to a private/public GitHub repo:
   ```powershell
   $git = "C:\FlutterSDK\flutter\bin\mingit\cmd\git.exe"
   & $git init
   & $git add .
   & $git commit -m "CAR TOWING APP Flutter Android & iOS project"
   & $git branch -M main
   & $git remote add origin https://github.com/<YOUR_USER>/<YOUR_REPO>.git
   & $git push -u origin main
   ```
2. Optional GitHub Repository Secrets for Play-signed release APK:
   - `ANDROID_KEYSTORE_BASE64` (base64 of `upload-keystore.jks`)
   - `ANDROID_KEYSTORE_PASSWORD`
   - `ANDROID_KEY_PASSWORD`
   - `ANDROID_KEY_ALIAS`
3. Open **GitHub → Actions → Build Mobile (Android APK & iOS)** -> download **`car-towing-app-release-apk`** (`app-release.apk`) to share as a WhatsApp document.

### Priority 2 — iOS Build & TestFlight (`macos-latest`)
- Runs `flutter build ios --release --no-codesign` automatically when Apple signing secrets are absent.
- Add Apple Distribution signing secrets (`APPLE_DISTRIBUTION_CERTIFICATE_P12_BASE64`, `APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD`, `APPLE_PROVISIONING_PROFILE_BASE64`, `APPLE_EXPORT_OPTIONS_PLIST_BASE64`) to generate a signed `.ipa` on the `macos-latest` runner for TestFlight / App Store upload.

---

## 5. Android In-App Update System (Direct APK Distribution)

Because **CAR TOWING APP** is distributed directly as an APK in addition to Play Store releases, the app includes an automatic and manual In-App Update system:

- **Remote Update Manifest**: `../app-update.json` (served over HTTPS at `https://raw.githubusercontent.com/yashpalgirase122/car-towing-app/main/app-update.json`).
- Supported JSON fields:
  ```json
  {
    "latest_version": "1.0.1",
    "minimum_supported_version": "1.0.0",
    "apk_download_url": "https://github.com/yashpalgirase122/car-towing-app/releases/download/v1.0.1/app-release.apk",
    "release_notes": "Summary of what changed in this release.",
    "force_update": false
  }
  ```
- **Behavior**:
  - Checks automatically once at app startup (and anytime from **Profile → Check for App Updates**).
  - Optional updates (`force_update: false` and `installed >= minimum_supported_version`) show **Update Now** and **Later** (dismissing snoozes startup popups for that version for 24 hours).
  - Mandatory updates (`force_update: true` or `installed < minimum_supported_version`) hide **Later** and block dismissal until updated.
  - Downloads only from `https://` URLs with live progress, verifies ZIP/APK archive headers + Android `PackageManager.getPackageArchiveInfo` + package ID match (`com.cartowing.car_towing_flutter`), prompts the user for Android **Install unknown apps** permission if needed, and opens the official Android Package Installer (`FileProvider` + `ACTION_VIEW`). **Silent/background installation is never attempted.**

### How to Publish a New Android APK Update
1. Bump `version` in `car_towing_flutter/pubspec.yaml` (e.g. `1.0.1+2`) and `SupabaseAppConfig.appVersion` / `appBuildNumber` in `lib/core/supabase_config.dart`.
2. Commit and push to GitHub `main` — `.github/workflows/build-mobile.yml` builds the new `app-release.apk`.
3. Download `car-towing-app-release-apk`, extract `app-release.apk`, and attach it to a new **GitHub Release** (e.g. tag `v1.0.1`) so it gets a permanent HTTPS download URL.
4. Update `../app-update.json` with the new `latest_version`, `apk_download_url`, `release_notes`, and `force_update` / `minimum_supported_version`, then commit and push `app-update.json` to `main`.
5. Already-installed Android apps detect the new version automatically on next launch and guide users through downloading and installing via Android's standard Package Installer.

---

## 6. Branding Assets Included
- Android adaptive/legacy launcher icons (`android/app/src/main/res/mipmap-*/ic_launcher.png`) and dark-navy launch splash (`drawable/launch_background.xml`, `drawable-v21/launch_background.xml`, `drawable/splash_logo.png`).
- iOS `AppIcon.appiconset` (20px to 1024x1024 opaque icons) and `LaunchScreen.storyboard` + `LaunchImage.imageset`.
