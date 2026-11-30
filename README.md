![Trail Offline — field maps, GPS, and GPX](docs/banner.svg)

[![Flutter CI](https://github.com/dan-tech-academy/trail-offline/actions/workflows/ci.yml/badge.svg)](https://github.com/dan-tech-academy/trail-offline/actions/workflows/ci.yml)
![Flutter 3.47](https://img.shields.io/badge/Flutter-3.47-02569B)
![Android and iOS](https://img.shields.io/badge/platform-Android%20%7C%20iOS-365B45)

**Trail Offline** is a Flutter map and GPS notebook for hikes and multi-day trips. Plan or import a route at home, save the topo map, then record your outing without cellular data. The initial offline map focus is the United States.

## Contents

- [Features](#features)
- [Screenshots](#screenshots)
- [Getting started](#getting-started)
- [Trail Pro](#trail-pro)
- [Data sources and licensing](#data-sources-and-licensing)
- [Limits and privacy](#limits-and-privacy)

## Features

| Before the trip | On the trail | Back home |
| --- | --- | --- |
| Add route points by tapping the map, import GPX, or browse map layers | Downloaded USGS contour and relief maps, GPS position, course, altitude, and coordinates | Review distance, time, ascent/descent, an elevation profile, and photo waypoints |
| Frame an area and choose a zoom range, or download around a saved route | Record, pause, resume, and add photo waypoints | Share a GPX or reopen a saved trail on the map |

Download sizes are estimates until the transfer completes. Reopen a map through **Offline → saved area**; the **Offline map** badge means the renderer reads SQLite exclusively and does not request network tiles. Free includes one region (up to 120 tiles); Pro enables additional regions and up to 1,200 tiles per region. Advanced satellite and hillshade layers are online-only.

## Screenshots

<img src="docs/screenshots/explore.png" alt="Mount Rainier topographic map" width="218"> <img src="docs/screenshots/offline-airplane.png" alt="Downloaded USGS map reopened in airplane mode" width="218"> <img src="docs/screenshots/recording-airplane.png" alt="GPS track being recorded without network" width="218"> <img src="docs/screenshots/gpx-profile.png" alt="Imported GPX elevation profile" width="218">

See [all light and dark screenshots and emulator verification notes](docs/screenshots/).

## Getting started

Use Flutter **3.47.7** (Dart **3.13.5**), JDK 17 and the Android SDK. iOS requires macOS and Xcode.

```sh
flutter doctor
flutter pub get
flutter run
flutter analyze
flutter test
flutter build apk --debug
```

### Android offline smoke test

1. In **Explore**, select the download icon, frame a small area around the default Mount Rainier view and download it at the suggested zoom range. Open it via **Offline**.
2. Enable airplane mode with `adb shell cmd connectivity airplane-mode enable` and check that Wi-Fi is off. Reopen the saved region and pan within its bounds. Map tiles must remain visible.
3. With GPS enabled, start **Record** and allow precise location while using the app. Feed points from the host (emulator console expects **longitude first**):

   ```sh
   adb emu geo fix -121.7530 46.8488 2150
   adb emu geo fix -121.7510 46.8495 2175
   adb emu geo fix -121.7490 46.8502 2200
   ```

   Wait briefly between points. Background the app between fixes, reopen it, then finish and check distance and ascent.
4. Copy a real GPX to the device with `adb push example.gpx /sdcard/Download/` (for example, gpxpy's [Korita–Žbevnica test track](https://github.com/tkrajina/gpxpy/blob/120b03988024816a789458383eb9e2fea3b4b3b1/test_files/korita-zbevnica.gpx)), then choose **Trails → Import GPX** and open it on the map. Turn airplane mode back off after testing.

## Trail Pro

The annual in-app product ID `trail_offline_pro_yearly` is **UNVERIFIED** on Google Play and the App Store. Purchases are disabled until an HTTPS verifier is configured with `--dart-define=TRAIL_RECEIPT_VERIFIER=https://…`. Override the product ID with `--dart-define=TRAIL_YEARLY_PRODUCT=…` if needed. Use an authorized test account with products configured before testing purchases.

The verifier (not included) receives `source`, `productId`, and `receipt` in a JSON POST. It must verify the store proof, product, subscription state and expiration against the applicable store API, and return `{"active":true,"expiresAt":"<UTC ISO 8601 timestamp>"}` for an active subscription. The app does not grant or acknowledge unverified purchases. Entitlements reload via store restore when the app starts online; existing downloads remain readable. For local UI development only, a debug build with `--dart-define=TRAIL_PRO_PREVIEW=true` unlocks the Pro interface without a transaction.

## Data sources and licensing

| Source | Use | Terms / attribution |
| --- | --- | --- |
| [OpenTopoMap](https://opentopomap.org/about) | Online topographic view | © OpenStreetMap contributors, SRTM; OpenTopoMap cartography [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/). Not bulk-downloaded by this app. |
| [OpenStreetMap](https://www.openstreetmap.org/copyright) | Online streets view | © OpenStreetMap contributors (ODbL). The public raster service [prohibits offline prefetch](https://operations.osmfoundation.org/policies/tiles/). |
| [USGS The National Map — USGS Topo](https://basemap.nationalmap.gov/arcgis/rest/services/USGSTopo/MapServer) | Online view and explicit offline-region downloads | This service describes the map inputs as public-domain and advertises `exportTilesAllowed: true`. Downloads are bounded and use a custom user agent. The high-detail coverage is U.S.-focused. |
| [Esri World Imagery](https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer) and [World Hillshade](https://services.arcgisonline.com/arcgis/rest/services/Elevation/World_Hillshade/MapServer) | Online Pro layers | Source credits are displayed on the map. Not bulk-downloaded. Confirm [Esri terms](https://www.esri.com/en-us/legal/terms/data-attributions) and any needed commercial access arrangements before a public or paid launch. |
| [OpenTopoData SRTM90m](https://www.opentopodata.org/datasets/srtm/) | Planning point elevations | NASA/USGS SRTM. Results are cached locally. The hosted API has rate and coverage limits. |

Online layer requests use the tile provider's standard browse cache; the downloadable cache is a separate SQLite database of XYZ image tiles. No proxies or public deployments are created by the app.

## Limits and privacy

- A planned route is a straight-line join of tapped points, not trail routing. Elevations are sampled at those points and may be missing. GPS course reports direction of travel, not a stationary compass bearing.
- Android recording uses a foreground location service while the app process is alive. Force-stop or process death ends GPS tracking, but reopening the app offers to resume or save the last checkpoint. Fixes after that checkpoint are lost (normally up to two seconds of fixes). iOS permission and background behavior need verification on an Apple device.
- Trails, photo attachments, elevation cache and map downloads live in the app's local storage. GPX export includes coordinates, names, elevation and times, not photo files. Online tiles and elevation lookups contact their mapped providers; nearest elevation requests contain the requested points.
- App maps and GPS can be incomplete or wrong. Carry an independent map and navigation backup; test downloads before relying on them.
