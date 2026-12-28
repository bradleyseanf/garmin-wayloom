import Toybox.Lang;
import Toybox.Position;
import Toybox.Time;

// Ask the device which satellite configuration it can provide. Older
// firmware, power modes and system policies can require the default.
function startPosition(listener as (Method(info as Position.Info) as Void)) as Boolean {
    if (Position has :hasConfigurationSupport) {
        try {
            if ((Position has :CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1_L5) &&
                 Position.hasConfigurationSupport(Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1_L5)) {
                Position.enableLocationEvents({:acquisitionType=>Position.LOCATION_CONTINUOUS,
                    :configuration=>Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1_L5},listener);
                return true;
            }
            if ((Position has :CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1) &&
                 Position.hasConfigurationSupport(Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1)) {
                Position.enableLocationEvents({:acquisitionType=>Position.LOCATION_CONTINUOUS,
                    :configuration=>Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1},listener);
                return true;
            }
        } catch (e) { /* Continue with the user's system configuration. */ }
    }
    return startDefaultPosition(listener);
}

function startDefaultPosition(listener as (Method(info as Position.Info) as Void)) as Boolean {
    try {
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS,listener);
        return true;
    } catch (e) { return false; }
}

function stopPosition() as Void {
    try { Position.enableLocationEvents(Position.LOCATION_DISABLE,null); }
    catch (e) { /* A revoked permission may have already stopped the feed. */ }
}

function freshFix(quality as Position.Quality, stamp as Number?, now as Number) as Boolean {
    return (quality == Position.QUALITY_GOOD || quality == Position.QUALITY_USABLE) &&
        (stamp == null || (stamp >= now-15 && stamp <= now+10));
}

// Both the empty screen and the map offer a retry on the same clock.
// The timer requests a single redraw when the action becomes available.
class GpsPrompt {
    private var retryAt as Number = 0;
    private var retrying as Boolean = false;

    function initialize() {}

    function start(now as Number) as Void {
        retryAt = now+20;
        retrying = false;
    }

    function lost(now as Number) as Void {
        // Show the loss even on a long walk. Keep any longer cooldown.
        if (retryAt < now+5) { retryAt = now+5; }
        retrying = false;
    }

    function tick(now as Number) as Boolean {
        if (retryAt == 0 || now < retryAt) { return false; }
        retryAt = 0;
        return true;
    }

    function available() as Boolean { return retryAt == 0; }

    function beginRetry(now as Number, fixed as Boolean) as Boolean {
        if (fixed || !available()) { return false; }
        retryAt = now+30;
        retrying = true;
        return true;
    }

    function text(enabled as Boolean, trail as Footpath) as String {
        if (trail.fix) { return "GPS ready"; }
        if (available()) { return "Retry GPS"; }
        if (!enabled) { return "Allow GPS"; }
        if (retrying) { return "Retrying GPS"; }
        return trail.base ? "GPS lost" : "Finding GPS";
    }
}

// An estimated position can center the map before a full 3D fix. It has
// its own lifetime and never mutates the trail, distance or route guidance.
class StartPin {
    var point as Footpath;
    var caption as String = "";
    var until as Number = 0;
    private var sourceTime as Number = 0;

    function initialize() { point = new Footpath(); }

    function usable(map as Neighborhood, now as Number) as Boolean {
        if (sourceTime == 0 || now > until || sourceTime > now+10 || !point.base) { return false; }
        var x = longitudeDelta(point.longitude,map.lon)*map.factor;
        var y = (map.lat-point.latitude)*111195.0d;
        return x.abs() <= map.radius && y.abs() <= map.radius;
    }

    function update(lat as Double, lon as Double, stamp as Number, now as Number, label as String, age as Number) as Boolean {
        if (stamp <= 0 || stamp > now+10 || stamp < now-age || stamp < sourceTime ||
            (stamp == sourceTime && caption.equals(label))) { return false; }
        if (!(lat >= -85.0d && lat <= 85.0d && lon >= -180.0d && lon <= 180.0d)) { return false; }
        point.locate(lat,lon,false);
        point.fix = false;
        sourceTime = stamp;
        caption = label;
        until = stamp+age;
        return true;
    }

    function reading(quality as Position.Quality, when as Number?, now as Number, lat as Double, lon as Double) as Boolean {
        if (when == null) { return false; }
        if (quality == Position.QUALITY_POOR) {
            return update(lat,lon,when,now,"Approximate",45);
        }
        if (quality != Position.QUALITY_NOT_AVAILABLE) {
            return update(lat,lon,when,now,"Last location",600);
        }
        return false;
    }

    function fromPhone(map as Neighborhood, values as Array<Number>, now as Number) as Boolean {
        if (values.size() != 3 || values[0] < -map.radius || values[0] > map.radius ||
            values[1] < -map.radius || values[1] > map.radius) { return false; }
        var lon = map.lon+values[0]/map.factor;
        if (lon > 180.0d) { lon -= 360.0d; }
        if (lon < -180.0d) { lon += 360.0d; }
        return update(map.lat-values[1]/111195.0d,lon,values[2],now,"iPhone estimate",120);
    }
}
