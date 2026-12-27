import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.Math;

// A WM1 tile is a complete neighborhood centered on a coarse grid. Each
// 3-byte point stores 2 meters per unit with the origin at (2048,2048).
function areaX(data as ByteArray, i as Number) as Number {
    return ((data[i]+((data[i+1]&15)<<8))-2048)*2;
}

function areaY(data as ByteArray, i as Number) as Number {
    return (((data[i+1]>>4)+(data[i+2]<<4))-2048)*2;
}

function longitudeDelta(a as Double, b as Double) as Double {
    var d = a-b;
    if (d > 180.0d) { return d-360.0d; }
    if (d < -180.0d) { return d+360.0d; }
    return d;
}

function eastMeters(lat as Double) as Double {
    return Math.cos(lat*3.141592653589793d/180.0d).toDouble()*111195.0d;
}

class Neighborhood {
    var data as ByteArray;
    var lat as Double = 0.0d;
    var lon as Double = 0.0d;
    var factor as Double = 0.0d;
    var radius as Number = 0;
    var digest as String = "";
    var offsets as Array<Number> = [];
    // 32 meter bins. The watch only decodes visible features during redraw.
    var boxes as Array<Number> = [];

    function initialize(raw as ByteArray) { data = raw; }

    function read() as Boolean {
        var b = data;
        if (b.size() < 28 || b.size() > MAX_BYTES || b[0] != 87 || b[1] != 77 || b[2] != 1 ||
            b[3] != 0 || offsets.size() != 0) { return false; }
        var north = b.decodeNumber(Lang.NUMBER_FORMAT_SINT32,{:offset=>4,:endianness=>Lang.ENDIAN_LITTLE}).toNumber();
        var east = b.decodeNumber(Lang.NUMBER_FORMAT_SINT32,{:offset=>8,:endianness=>Lang.ENDIAN_LITTLE}).toNumber();
        var count = b[14]+(b[15]<<8);
        radius = b[12]+(b[13]<<8);
        if (count < 1 || count > 740 || radius < 150 || radius > 2800 || north < -85000000 ||
            north > 85000000 || east < -180000000 || east > 180000000) { return false; }
        lat = north/1000000.0d;
        lon = east/1000000.0d;
        factor = eastMeters(lat);
        var at = 16;
        for (var i = 0; i < count; i++) {
            if (at+6 > b.size()) { return false; }
            var kind = b[at];
            var n = b[at+1];
            if (kind < 1 || kind > 4 || n < 2 || n > 80 || at+6+n*3 > b.size()) { return false; }
            offsets.add(at);
            if (b[at+2] > b[at+3] || b[at+4] > b[at+5]) { return false; }
            boxes.add(b[at+2] | (b[at+3]<<8) | (b[at+4]<<16) | (b[at+5]<<24));
            at += 6;
            if (kind == 3) {
                var last = at + (n-1)*3;
                if (n < 4 || n > 60 || b[at] != b[last] || b[at+1] != b[last+1] ||
                    b[at+2] != b[last+2]) { return false; }
            }
            at += 3*n;
        }
        if (at != b.size()) { return false; }
        digest = checksum(data);
        return true;
    }
}

function areaFrom(raw as Object?) as Neighborhood? {
    if (!(raw instanceof ByteArray)) { return null; }
    var area = new Neighborhood(raw);
    return area.read() ? area : null;
}

function savedArea() as Neighborhood? {
    try { return areaFrom(Storage.getValue("nearby")); } catch (e) { return null; }
}

// The live trail only lives in RAM. A background sync never receives a fix.
class Footpath {
    var xs as Array<Number> = [];
    var ys as Array<Number> = [];
    var latitude as Double = 0.0d;
    var longitude as Double = 0.0d;
    var anchorLat as Double = 0.0d;
    var anchorLon as Double = 0.0d;
    var x as Float = 0.0f;
    var y as Float = 0.0f;
    var fix as Boolean = false;
    var distance as Float = 0.0f;
    var base as Boolean = false;
    private var scale as Double = 0.0d;

    function initialize() {}

    function locate(lat as Double, lon as Double, tracing as Boolean) as Void {
        if (!(lat >= -90.0d && lat <= 90.0d && lon >= -180.0d && lon <= 180.0d)) { return; }
        latitude = lat;
        longitude = lon;
        if (!base || xs.size() == 0) {
            scale = eastMeters(lat);
            anchorLat = lat;
            anchorLon = lon;
            base = true;
        }
        fix = true;
        x = (longitudeDelta(lon,anchorLon)*scale).toFloat();
        y = ((anchorLat-lat)*111195.0d).toFloat();
        if (!tracing) { return; }
        var n = xs.size();
        if (n > 0) {
            var step = lengthOf(x.toNumber()-xs[n-1],y.toNumber()-ys[n-1]);
            if (step < 8.0f) { return; }
            distance += step;
        }
        if (n >= 320) {
            for (var i = 1; i < 160; i++) {
                xs[i] = xs[i*2];
                ys[i] = ys[i*2];
            }
            xs = xs.slice(0,160);
            ys = ys.slice(0,160);
        }
        xs.add(x.toNumber());
        ys.add(y.toNumber());
    }
}
