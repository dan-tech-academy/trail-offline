# Android emulator screenshots

These are framebuffer captures from a debug APK on an Android 36 (AOSP) emulator.

- [Explore](explore.png): OpenTopoMap loaded around Mount Rainier.
- [Airplane mode](offline-airplane.png): downloaded five USGS tiles at zooms 11–12, enabled airplane mode, disabled Wi-Fi, cold-launched the app, and reopened the 0.21 MB area from **Offline**.
- [GPS recording](recording-airplane.png): injected three GPS fixes, two while the app was backgrounded with Android's location foreground service active. The app returned to the foreground in airplane mode and showed a 0.83 km track and 104 m ascent.
- [GPX profile](gpx-profile.png): imported the public [Korita–Žbevnica test track](https://github.com/tkrajina/gpxpy/blob/120b03988024816a789458383eb9e2fea3b4b3b1/test_files/korita-zbevnica.gpx) through Android's file picker with airplane mode still on. The app displayed 871 track points, two waypoints, 14.91 km, and the elevation profile.
- [GPX on the map](gpx-map.png): selected **Show on map**, then restored network access and selected OpenTopoMap to see the imported segments and waypoint pins on terrain.
