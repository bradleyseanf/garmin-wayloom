# Wayloom

Open Wayloom and look for **GPS ready** with a solid blue dot. Your trail is lime and the dot at its far end marks your start. North is up.

Drag or swipe to look around. You can also tap a street to center it. Tap **+** or **−** to zoom. A bright green target means you’re browsing. Tap it to follow your position again. If your dot leaves the screen, **Recenter** points back to it. Use the top-left **×** or the Back button to exit.

A street or trail name above the scale belongs to the blue dot, even when you pan. It disappears at uncertain intersections, away from mapped paths, or when the map has no name. For maps saved before Fieldpin 1.2, tap **Update my area** once to add names. Names work offline.

## Save nearby streets

Pair your watch in Garmin Connect, then select and confirm it in [Fieldpin](https://github.com/bradleyseanf/fieldpin-ios). Tap **Maps** and **Use my area**. Allow a location reading. Open Wayloom near the phone and keep Fieldpin open until the watch reports **Map saved**.

If GPS is ready but the streets are missing, tap **Get streets**. If you’ve left your saved map, tap **Update area**. Keep Fieldpin open on the phone. Go to **Maps** and use **Use my area** or **Update my area** if needed. Wayloom tries a wider view first when no streets are visible. If you zoomed in, tap **Zoom out**.

Fieldpin 1.2 or later offers **Automatic map sync** after you save an area for this watch. It starts off. With permission, the iPhone can download new streets near the edge of your map. Background delivery depends on iOS. Open **Maps** to check after a trip. OpenFreeMap receives a rough area and IP address. [Fieldpin privacy](https://github.com/bradleyseanf/fieldpin-ios/blob/main/PRIVACY.md)

The watch accepts a new area when Wayloom is open and connected. The previous map stays available until the replacement is complete. Changing areas keeps the current trail. Removing the phone copy leaves the saved watch map available. Exiting the standalone app clears its trail.

## Waiting for GPS

**Map saved** confirms the transfer. The GPS status stays at the top. The watch gives a short vibration at the first good position. **GPS lost** means the position is stale. A hollow ring marked **iPhone estimate**, **Approximate** or **Last location** can help you orient yourself. An estimate never adds distance or draws your trail. The iPhone estimate is rounded to a 50 m grid and expires two minutes after the reading.

While **Finding GPS** is on screen, go outside away from tall buildings and trees and stay still. The first fix can take several minutes. If you see **Allow GPS**, check the app’s location permission.

**Retry GPS** appears after 20 seconds without a first fix, or shortly after **GPS lost**. Tap it at the top of the map or on the opening screen if you have no saved streets. **Retrying GPS** confirms the watch has restarted its search. Give it at least 30 seconds before trying again. Your map stays where you left it. Tap the crosshair to follow your position.

If the watch still cannot find a position, sync it with Garmin Connect and compare with Garmin’s outdoor Run screen in the same spot. [Garmin’s satellite reception guide](https://www8.garmin.com/manuals/webhelp/GUID-2CF5620C-E585-4E0A-9CC3-9565533EEE4D/EN-US/GUID-8F933BDD-AE3F-447F-9A06-64C4A3257DA5.html) covers satellite data and reception.

## Watch buttons

Use **Up** and **Down** to zoom. Press **Start** for the menu. Choose **Pan map** and press **Start** to change axis. **Back** returns to your position.

## During a Garmin activity

[Find your model](https://bradleyseanf.github.io/fieldpin-ios/watches/) &nbsp; [Workout ZIP](https://github.com/bradleyseanf/garmin-wayloom/releases/latest/download/WayloomWorkout-Watches.zip) &nbsp; [Venu 4 41 mm](https://github.com/bradleyseanf/garmin-wayloom/releases/latest/download/WayloomWorkout-41mm.prg) &nbsp; [Venu 4 45 mm](https://github.com/bradleyseanf/garmin-wayloom/releases/latest/download/WayloomWorkout-45mm.prg)

This optional data field lets Garmin’s Run or Walk activity keep recording while you look at the map. It has separate storage and a separate install. Use the regular Wayloom app for a quick look without recording.

1. Choose your model folder in the ZIP. For a direct Venu 4 download, rename it `WAYRUN.PRG`. Copy `WAYRUN.PRG` to `GARMIN/APPS` and disconnect.
2. Choose the activity, open settings and select **Data Screens**. Add a screen with one field. Choose **Connect IQ** and **Wayloom Workout**.
3. Display that screen once with Fieldpin open nearby. Let it save its own copy of the map. Start your Garmin activity as usual.

Garmin controls recording and any subsequent sync to Strava. The field does not create a second activity. See [Venu 4 data screens](https://www8.garmin.com/manuals/webhelp/GUID-2CF5620C-E585-4E0A-9CC3-9565533EEE4D/EN-US/GUID-638CD68D-11B0-4D9C-B8B7-E28D15EC4566.html).

## Planned routes

For a course with turn cues, open **Map options** and **Planned routes** in Fieldpin. [Send a course](https://github.com/bradleyseanf/fieldpin-ios/blob/dev/docs/ROUTES.md) to one of three slots. On the watch use the map menu and **Planned routes**. Swipe to switch courses. Remove one from its menu.

The route line follows the file. Turn cues are inferred from bends. An off-course line points to the nearest part of the course and can cross fences or water. There is no street routing, automatic rerouting or guarantee of path access. Use a backup and check conditions.

## Map data and privacy

Your phone requests a small group of public map tiles directly from [OpenFreeMap](https://openfreemap.org/). It sees the rough area, app name and IP address. No live GPS trail or route goes to the tile provider. Street detail varies and is simplified for the watch. The standalone trail stays in memory and ends when you exit.

OpenFreeMap © [OpenMapTiles](https://openmaptiles.org/) © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright). Map data is available under the [ODbL](../licenses/ODbL-1.0.txt). The screenshots use a synthetic walk in Central Park. The [route fixture](../test-resources/course.json) and [source geometry](https://github.com/bradleyseanf/fieldpin-ios/tree/dev/docs/example) are reserved for tests.
