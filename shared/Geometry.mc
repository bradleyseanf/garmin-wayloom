import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.StringUtil;
import Toybox.Cryptography;
import Toybox.WatchUi;

const CHUNK_BYTES = 900;
const MAX_BYTES = 18000;
const MAX_AREA_BYTES = 24300;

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

// WM and WL both use signed little-endian microdegrees. decodeNumber
// arrived in CIQ 3.1. The high byte supplies the sign of the 32-bit word.
function mapCoordinate(b as ByteArray, at as Number) as Number {
    return b[at] | (b[at+1]<<8) | (b[at+2]<<16) | (b[at+3]<<24);
}
