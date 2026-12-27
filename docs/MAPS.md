# Reading a route

<img alt="Blue marker following the lime route" src="images/navigation.png" width="210"> &nbsp; <img alt="Orange line showing the nearest point on the track" src="images/rejoin.png" width="210">

The display stays north up. The white dot marks the start. Orange marks a separate finish. A blue dot shows your GPS fix. The small pointer follows the course in its planned direction.

The upper arrow points to the next inferred turn. The distance beside it is measured **along the route**. A short vibration warns of a bend within 60 meters. Long curves, crossings and parallel paths can produce missed or ambiguous cues. The app has no street names, routing engine, activity recording or background tracking.

More than 40 meters from the course, the marker turns orange. The line shows the nearest point on the track. It can cross water, fences or dangerous terrain. Return by a safe path. Normal guidance resumes within 25 meters. When a usable fix drops out, the watch goes back to **Finding GPS** after 15 seconds. Keep a backup map and follow posted directions.

## Offline routes

Wayloom stores three personal routes and one permanent example. Select a route and use the menu to remove it. The watch checks the complete transfer before saving it. Keep Fieldpin open until the route appears. A disconnected phone is fine once the route is on the watch. GPS starts only when you select Start and stops on exit. The app doesn't transmit or log your live position.

The [Fieldpin route guide](https://github.com/bradleyseanf/fieldpin-ios/blob/dev/docs/ROUTES.md) covers GPX, local map files and limits. Without a map file, a GPX still gives you the course and inferred turn cues. Map features are simplified for the round screen. The chosen map may omit paths, crossings, buildings or hazards.

## Included data

The Reservoir loop in Central Park, New York is an example for exploring the interface. Data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), extracted on 27 December 2026. The sample and its derived database are available under the [Open Database License 1.0](../licenses/ODbL-1.0.txt), separately from the MIT software.

[Watch data](../resources/course.json) contains the whole example as a base64 encoded binary. The [reader](../source/Course.mc) specifies the little-endian format. The same route, source GPX and all selected map features are available as [readable files in Fieldpin](https://github.com/bradleyseanf/fieldpin-ios/blob/dev/docs/ROUTES.md). Screenshots use synthetic GPS playback.
