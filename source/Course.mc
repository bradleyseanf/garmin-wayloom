import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.StringUtil;
import Toybox.Cryptography;
import Toybox.WatchUi;

const CHUNK_BYTES = 900;
const MAX_BYTES = 18000;

function unbase64(text as String) as ByteArray? {
    try {
        return StringUtil.convertEncodedString(text,{
            :fromRepresentation=>StringUtil.REPRESENTATION_STRING_BASE64,
            :toRepresentation=>StringUtil.REPRESENTATION_BYTE_ARRAY
        }) as ByteArray;
    } catch (e) { return null; }
}

function checksum(bytes as ByteArray) as String {
    var hasher = new Cryptography.Hash({:algorithm => Cryptography.HASH_SHA256});
    hasher.update(bytes);
    return StringUtil.convertEncodedString(hasher.digest(),{
        :fromRepresentation=>StringUtil.REPRESENTATION_BYTE_ARRAY,
        :toRepresentation=>StringUtil.REPRESENTATION_STRING_BASE64
    }) as String;
}

function exampleBytes() as ByteArray? {
    var resource = WatchUi.loadResource(Rez.JsonData.Reservoir) as Array<Object?>;
    var item = resource[0];
    return item instanceof String ? unbase64(item) : null;
}

function squared(x as Float, y as Float) as Float { return x*x+y*y; }

function lengthOf(x as Number,y as Number) as Float {
    return Math.sqrt(squared(x.toFloat(),y.toFloat())).toFloat();
}

function measure(meters as Float, miles as Boolean) as String {
    if (miles) {
        if (meters < 160) { return (meters*3.28084f).format("%.0f")+" ft"; }
        return (meters/1609.344f).format("%.2f")+" mi";
    }
    if (meters < 1000) { return meters.format("%.0f")+" m"; }
    return (meters/1000.0f).format("%.2f")+" km";
}

class Feature {
    var kind as Number;
    var x as Array<Number> = [];
    var y as Array<Number> = [];
    var west as Number = 32000;
    var east as Number = -32000;
    var north as Number = 32000;
    var south as Number = -32000;

    function initialize(type as Number) { kind = type; }

    function add(a as Number,b as Number) as Void {
        x.add(a);
        y.add(b);
        if (a < west) { west = a; }
        if (a > east) { east = a; }
        if (b < north) { north = b; }
        if (b > south) { south = b; }
    }
}

class Course {
    var title as String = "";
    var lat as Number = 0;
    var lon as Number = 0;
    var lonFactor as Double = 0.0d;
    var track as Feature;
    var distance as Array<Float> = [];
    var turns as Array<Number> = [];
    var directions as Array<Number> = [];
    var base as Array<Feature> = [];
    var total as Float = 0.0f;

    function initialize() { track = new Feature(0); }

    private function short(bytes as ByteArray, at as Number) as Number {
        var v = bytes[at] + (bytes[at+1]<<8);
        return v > 32767 ? v-65536 : v;
    }

    private function points(data as ByteArray, at as Number, size as Number, result as Feature) as Boolean {
        if (at + 4*size > data.size()) { return false; }
        for (var i = 0; i < size; i++) {
            var x = short(data,at);
            var y = short(data,at+2);
            if (x.abs() > 32000 || y.abs() > 32000) { return false; }
            if (result.kind == 0) {
                if (i > 0) {
                    var delta = lengthOf(x-result.x[i-1],y-result.y[i-1]);
                    if (delta < 0.5f) { return false; }
                    total += delta;
                }
                distance.add(total);
            }
            result.add(x,y);
            at += 4;
        }
        return true;
    }

    // Parse into a fresh instance. A failed validation never replaces the
    // current course. Coordinates are local meters, east and south positive.
    function read(data as ByteArray) as Boolean {
        if (data.size() < 28 || data.size() > MAX_BYTES || data[0] != 87 || data[1] != 76 ||
            data[2] != 1 || data[3] > 1 || track.x.size() > 0) { return false; }
        lat = data.decodeNumber(Lang.NUMBER_FORMAT_SINT32,{:offset=>4,:endianness=>Lang.ENDIAN_LITTLE}).toNumber();
        lon = data.decodeNumber(Lang.NUMBER_FORMAT_SINT32,{:offset=>8,:endianness=>Lang.ENDIAN_LITTLE}).toNumber();
        if (lat < -85000000 || lat > 85000000 || lon < -180000000 || lon > 180000000) { return false; }
        lonFactor = Math.cos(lat.toDouble()*3.141592653589793d/180000000.0d).toDouble()*0.111195d;
        var n = short(data,12);
        var k = short(data,14);
        var layers = short(data,16);
        var chars = data[18];
        if (n < 2 || n > 640 || k < 0 || k > 160 || layers < 0 || layers > 400 || chars < 1 ||
            chars > 20 || 19+chars+4*n+3*k > data.size() || (data[3] == 1) != (layers != 0)) { return false; }
        var at = 19;
        for (var i = 0; i < chars; i++) {
            if (data[at] < 32 || data[at] > 126) { return false; }
            title += data[at].toChar().toString();
            at++;
        }
        if (!points(data,at,n,track) || total < 20 || total > 160000) { return false; }
        at += n*4;
        var previous = 0;
        for (var c = 0; c < k; c++) {
            var index = short(data,at);
            var turn = data[at+2];
            if (index <= previous || index >= n-1 || turn < 1 || turn > 3) { return false; }
            turns.add(index);
            directions.add(turn);
            previous = index;
            at += 3;
        }
        for (var j = 0; j < layers; j++) {
            if (at+3 > data.size()) { return false; }
            var kind = data[at];
            var count = short(data,at+1);
            if (kind < 1 || kind > 4 || count < 2 || count > 96 || (kind == 3 && (count > 60 || count < 4))) {
                return false;
            }
            var line = new Feature(kind);
            at += 3;
            if (!points(data,at,count,line)) { return false; }
            if (kind == 3 && (line.x[0] != line.x[count-1] || line.y[0] != line.y[count-1])) { return false; }
            base.add(line);
            at += 4*count;
        }
        return at == data.size();
    }

    function xFor(longitude as Double) as Float {
        return ((longitude*1000000.0d-lon)*lonFactor).toFloat();
    }

    function yFor(latitude as Double) as Float {
        return ((lat-latitude*1000000.0d)*0.111195d).toFloat();
    }
}

function parseCourse(data as ByteArray?) as Course? {
    if (data == null) { return null; }
    var course = new Course();
    if (!course.read(data)) { return null; }
    return course;
}
