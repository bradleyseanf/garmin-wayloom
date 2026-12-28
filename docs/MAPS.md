# Wayloom

[Wayloom](https://apps.garmin.com/apps/608603db-51bb-4feb-8157-151a5f462a45) and [Wayloom Workout](https://apps.garmin.com/apps/743b9615-a5d4-4a7c-8662-09d160ec1c02) are awaiting Connect IQ review. The links may not open yet. Once available, install your choice from Connect IQ and sync your watch in Garmin Connect.

Use the app to explore a map or [add the workout field to an activity](#during-a-garmin-activity). Both can show a trail without your phone.

## Follow your position

Open Wayloom and look for **GPS ready** with a solid blue dot. Your trail is lime and the dot at its far end marks your start. North is up.

Drag or swipe to look around. You can also tap a street to center it. Tap **+** or **−** to zoom. A bright green target means you’re browsing. Tap it to follow your position again. If your dot leaves the screen, **Recenter** points back to it. Use the top-left **×** or the Back button to exit.

A street or trail name above the scale belongs to the blue dot, even when you pan. It disappears at uncertain intersections, away from mapped paths, or when the map has no name. If an older map lacks names, choose **Update my area** in Fieldpin. Names work offline.

## Save nearby streets

Optional maps and courses use [Fieldpin Watch Tools](https://apps.apple.com/app/id6852918972) on an iPhone with iOS 17 or later. The App Store link will open at release.

1. Pair and sync the watch in [Garmin Connect](https://apps.apple.com/app/id583446403). Leave Bluetooth on.
2. Open **Fieldpin** and tap **Choose watch**. Select your watch in Garmin Connect and confirm it in Fieldpin.
3. While online, open **Maps**, tap **Use my area** and allow a location reading. For the standalone map, open Wayloom near the phone. Keep Fieldpin open until the watch says **Map saved**.

If GPS is ready but the streets are missing, tap **Get streets**. If you’ve left your saved map, tap **Update area**. Keep Fieldpin open on the phone. In **Maps**, choose **Use my area** or **Update my area** if needed. Wayloom tries a wider view first when no streets are visible. If you zoomed in, tap **Zoom out**.

After saving your first area, you can turn on **Automatic map sync**. This option is off by default. With Always and Precise Location plus Background App Refresh, the iPhone can download new streets near the edge of your map without opening Fieldpin. Background delivery depends on iOS, especially after a force-quit. Open **Maps** only if a background update was prevented.

While Wayloom or the enabled Workout map is visible and connected, it checks for a newer cached area periodically when Automatic map sync is enabled, even if a phone notification was missed. It can transfer the map without reopening Fieldpin. An inactive watch app checks on its next opening; the watch does not launch itself. The previous map stays available until the replacement is complete. Changing areas keeps the current trail. Removing the phone copy leaves the saved watch map available. Exiting the standalone app clears its trail.

## Waiting for GPS

**Map saved** confirms the transfer. The GPS status stays at the top. The watch gives a short vibration at the first good position. **GPS lost** means the position is stale. A hollow ring marked **iPhone estimate**, **Approximate** or **Last location** can help you orient yourself. An estimate never adds distance or draws your trail. The iPhone estimate is rounded to a 50 m grid and expires two minutes after the reading.

While **Finding GPS** is on screen, go outside away from tall buildings and trees and stay still. The first fix can take several minutes. If you see **Allow GPS**, check the app’s location permission.

**Retry GPS** appears after 20 seconds without a first fix, or shortly after **GPS lost**. Tap it at the top of the map or on the opening screen if you have no saved streets. **Retrying GPS** confirms the watch has restarted its search. Give it at least 30 seconds before trying again. Your map stays where you left it. Tap the crosshair to follow your position.

If the watch still cannot find a position, sync it with Garmin Connect and compare with Garmin’s outdoor Run screen in the same spot. [Garmin’s satellite reception guide](https://www8.garmin.com/manuals/webhelp/GUID-2CF5620C-E585-4E0A-9CC3-9565533EEE4D/EN-US/GUID-8F933BDD-AE3F-447F-9A06-64C4A3257DA5.html) covers satellite data and reception.

## Watch buttons

Use **Up** and **Down** to zoom. Press **Start** for the menu. Choose **Pan map** and press **Start** to change axis. **Back** returns to your position.

## During a Garmin activity

[Wayloom Workout](https://apps.garmin.com/apps/743b9615-a5d4-4a7c-8662-09d160ec1c02) is a separate Connect IQ data field. It uses the activity’s position and distance. You can use it without installing the Wayloom app.

1. In Fieldpin, open **Watch → Wayloom** and turn on **Workout map**. You can also find the switch in **Maps** below **Automatic map sync** after saving an area.
2. Install **Wayloom Workout** from Connect IQ if needed. Choose Run or Walk when Garmin asks, then sync in Garmin Connect.
3. [Save your area in Fieldpin](#save-nearby-streets). Show the map screen in Run or Walk near your iPhone until Fieldpin says **Map synced**.

**No map screen?** On your watch, open the activity settings and choose **Data Screens → Add New**. Select a one-field layout. Tap the field and choose **Connect IQ Fields → Wayloom Workout**. Repeat for each activity you use. On smaller layouts the field may only show distance or GPS status.

The switch is available in Fieldpin 1.3.1 and later. It controls transfers to this watch. Turning it off leaves the existing offline map in place. **Automatic map sync** separately controls when your iPhone downloads a new area.

Garmin controls recording and any subsequent sync to Strava. The field does not create a second activity. See [Venu 4 data screens](https://www8.garmin.com/manuals/webhelp/GUID-2CF5620C-E585-4E0A-9CC3-9565533EEE4D/EN-US/GUID-638CD68D-11B0-4D9C-B8B7-E28D15EC4566.html).

## Planned routes

In Fieldpin, open **Maps**, then **Map options** and **Planned routes**. Choose **Import GPX**, then **Send to watch**. In Wayloom’s menu, choose **Planned routes** and **Receive route**. Keep both apps open until the transfer finishes. Find up to three saved courses under **Planned routes** on the watch. Swipe to switch courses. Remove one from its menu.

The route line follows the file. Turn cues are inferred from bends. An off-course line points to the nearest part of the course and can cross fences or water. There is no street routing, automatic rerouting or guarantee of path access. Use a backup and check conditions.

## Map data and privacy

When your iPhone downloads streets, [OpenFreeMap](https://openfreemap.org/) receives the approximate area, app name and IP address. No live GPS trail or route goes to the tile provider. Street detail varies and is simplified for the watch. The standalone trail stays in memory and ends when you exit.

OpenFreeMap © [OpenMapTiles](https://openmaptiles.org/) © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright). Map data is available under the [ODbL](../licenses/ODbL-1.0.txt). The screenshots use a synthetic walk in Central Park.

[Privacy policy](https://bradleyseanf.github.io/fieldpin-ios/privacy/)
