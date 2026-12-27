import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;

// WM1 and WM2 share the same neighborhood centered on a coarse grid. Each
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
    // WM2 stores a byte-sized name id per feature, then length-prefixed UTF-8.
    // Keep both tables in the original byte buffer. Zero means a WM1 map.
    var nameIndex as Number = 0;

    function initialize(raw as ByteArray) { data = raw; }

    // Check scalar boundaries without creating hundreds of temporary strings.
    // Reject overlong sequences, surrogates, control codes and bidi overrides.
    private function validName(at as Number, end as Number) as Boolean {
        var b = data;
        var visible = false;
        while (at < end) {
            var code = b[at];
            at++;
            if (code < 0x20 || code == 0x7F) { return false; }
            if (code < 0x80) {
                if (code != 0x20) { visible = true; }
                continue;
            }
            if (code < 0xC2 || code > 0xF4) { return false; }
            var extra = code < 0xE0 ? 1 : (code < 0xF0 ? 2 : 3);
            if (at+extra > end) { return false; }
            code &= 0x3F >> extra;
            for (var j = 0; j < extra; j++) {
                var tail = b[at];
                at++;
                if ((tail&0xC0) != 0x80) { return false; }
                code = (code<<6) | (tail&0x3F);
            }
            // Preserve the two spelling joiners accepted by Fieldpin. A
            // joiner alone is not a visible name. Keep bidi controls blocked.
            if (code == 0x200C || code == 0x200D) { continue; }
            if (code < 0xA0 || (extra == 2 && code < 0x800) || (extra == 3 && code < 0x10000) ||
                (code >= 0xD800 && code <= 0xDFFF) || code > 0x10FFFF || code == 0x061C ||
                (code >= 0x200B && code <= 0x200F) || (code >= 0x2028 && code <= 0x202E) ||
                (code >= 0x2060 && code <= 0x206F) || code == 0xFEFF) { return false; }
            if (code != 0xA0 && code != 0x1680 && (code < 0x2000 || code > 0x200A) &&
                code != 0x202F && code != 0x205F && code != 0x3000) { visible = true; }
        }
        return visible;
    }

    private function readNames(at as Number) as Boolean {
        var b = data;
        var end = b.size();
        var n = offsets.size();
        if (at+1+n > end) { return false; }
        var names = b[at];
        at++;
        if (names == 0) { return false; }
        var start = at;
        for (var j = 0; j < n; j++) {
            var id = b[at];
            at++;
            if (id > names || (id != 0 && b[offsets[j]] == 3)) { return false; }
        }
        for (var j = 0; j < names; j++) {
            if (at >= end) { return false; }
            var size = b[at];
            at++;
            if (size < 1 || size > 48 || at+size > end || !validName(at,at+size)) { return false; }
            at += size;
        }
        if (at != end) { return false; }
        nameIndex = start;
        return true;
    }

    // Only decode a label when the selected street changes.
    function nameFor(id as Number) as String? {
        if (nameIndex == 0 || id < 1 || id > data[nameIndex-1]) { return null; }
        var at = nameIndex+offsets.size();
        for (var j = 1; j < id; j++) { at += 1+data[at]; }
        return StringUtil.convertEncodedString(data.slice(at+1,at+1+data[at]),{
            :fromRepresentation=>StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation=>StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :encoding=>StringUtil.CHAR_ENCODING_UTF8
        }) as String;
    }

    function read() as Boolean {
        var b = data;
        if (b.size() < 28 || b.size() > MAX_AREA_BYTES || b[0] != 87 || b[1] != 77 || (b[2] != 1 && b[2] != 2) ||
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
        if (at > MAX_BYTES || (b[2] == 1 ? at != b.size() : !readNames(at))) { return false; }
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
