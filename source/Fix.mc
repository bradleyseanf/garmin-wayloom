import Toybox.Lang;
import Toybox.Position;
import Toybox.Time;

// Ask the device which satellite configuration it can provide. Older
// firmware, power modes and system policies can require the default.
function startPosition(listener as (Method(info as Position.Info) as Void)) as Boolean {
    try {
        var best = Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1_L5;
        var all = Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1;
        if (Position.hasConfigurationSupport(best)) {
            Position.enableLocationEvents({:acquisitionType=>Position.LOCATION_CONTINUOUS,
                                           :configuration=>best},listener);
            return true;
        }
        if (Position.hasConfigurationSupport(all)) {
            Position.enableLocationEvents({:acquisitionType=>Position.LOCATION_CONTINUOUS,
                                           :configuration=>all},listener);
            return true;
        }
    } catch (e) { /* Continue with the user's system configuration. */ }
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
