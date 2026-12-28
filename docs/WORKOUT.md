# Wayloom Workout: Garmin activity data field

[Install Wayloom Workout from Connect IQ](https://apps.garmin.com/apps/743b9615-a5d4-4a7c-8662-09d160ec1c02). Wayloom Workout is a separate download from [Wayloom](https://apps.garmin.com/apps/608603db-51bb-4feb-8157-151a5f462a45), the standalone watch app. Garmin requires a separate app type for data fields. Workout does not require the standalone app, and you do not open it as a separate activity.

The field uses the native activity's GPS position and elapsed distance to display a north-up map and a breadcrumb trail. Garmin owns workout recording, pause, reset, and subsequent sync to Strava. The field does not start a second GPS session or create a duplicate activity. It works without a phone for the GPS trail; offline streets are optional.

## Set up once for each activity

1. Install **Wayloom Workout** from Connect IQ on a supported watch. Choose Run or Walk if Garmin prompts you to associate it with an activity, then sync in Garmin Connect.
2. If the map screen was not added automatically, open the settings for the native **Run** or **Walk** activity on your watch.
3. Choose **Data Screens → Add New**, then a one-field layout. Tap the field and choose **Connect IQ Fields → Wayloom Workout**. A full-screen layout is recommended; labels and some paths may differ by watch.
4. Repeat for each activity where you want a map. Start the native Garmin activity and scroll to its Wayloom Workout screen.

See [Venu 4 data screens](https://www8.garmin.com/manuals/webhelp/GUID-2CF5620C-E585-4E0A-9CC3-9565533EEE4D/EN-US/GUID-638CD68D-11B0-4D9C-B8B7-E28D15EC4566.html).

## Optional offline streets

For street maps, use [Fieldpin Watch Tools](https://apps.apple.com/app/id6852918972) on an iPhone with iOS 17 or later. The App Store link will open at release.

1. Pair and sync your watch using [Garmin Connect](https://apps.apple.com/app/id583446403). Leave Bluetooth on.
2. Open Fieldpin, tap **Choose watch**, select your watch in Garmin Connect and confirm it in Fieldpin.
3. Enable **Workout map** under **Watch → Wayloom** (or in **Maps** below **Automatic map sync** after saving an area). This switch is available in Fieldpin 1.3.1 and later.
4. While online, open **Maps** in Fieldpin, choose **Use my area** and allow a location reading. Display the Wayloom Workout data screen in Run or Walk near your phone. Keep Fieldpin open until it says **Map synced**.

Wayloom Workout saves its own map on the watch. If you also installed Wayloom, open the standalone app near Fieldpin separately to save streets there. Once the field has its map, you can leave your iPhone behind.

### Automatic map sync

**Workout map** controls whether Fieldpin transfers streets to this watch's Wayloom Workout data field. Turning it off leaves the existing offline map in place. It does not install, enable or remove the Garmin data field.

**Automatic map sync** separately controls when your iPhone downloads a new area. It is off by default; grant Always and Precise Location and enable Background App Refresh for background updates. While the enabled Workout map is visible and connected, it periodically checks for a newer cached area, about every two minutes. It can transfer the map without reopening Fieldpin. Open Fieldpin again if iOS prevented background work, especially after a force-quit. An inactive map checks when shown again; the watch does not launch itself. The previous map remains until the replacement is complete.

## Troubleshooting

- **I only installed Wayloom, but it is missing from my data screens.** Install [Wayloom Workout](https://apps.garmin.com/apps/743b9615-a5d4-4a7c-8662-09d160ec1c02) as well, then follow the one-time data screen setup. Keeping Wayloom is optional.
- **I installed Workout but cannot find it in the app launcher.** It is a data field, not a launcher app. Open your Run or Walk data screens.
- **No map screen or only a distance/GPS label.** Check the field is configured for the correct activity, choose a one-field layout and scroll to the screen. Small layouts can show only distance or GPS status.
- **Finding GPS.** Go outside and wait for Garmin's native activity GPS. Workout uses the activity's position; it does not start a separate GPS service.
- **No streets.** The trail can work without downloaded streets. For offline streets, make sure Fieldpin's **Workout map** setting is on and show the Workout data screen near your phone until Fieldpin confirms sync. If needed, open Fieldpin and choose **Update my area**.
- **Can I pan/zoom or follow an imported GPX route?** Those are standalone Wayloom features: [pan and zoom](MAPS.md#follow-your-position) and [planned routes](MAPS.md#planned-routes). They are not features of the Workout field. The field is a map screen within your native activity.

[Map data and privacy](MAPS.md#map-data-and-privacy)
