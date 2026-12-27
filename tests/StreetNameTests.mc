import Toybox.Lang;
import Toybox.System;
import Toybox.Test;

// Two roads through (0,0). The east-west street is id 1 and the north-south
// trail is id 2. All coordinates here are fabricated.
function streetCrossing() as ByteArray {
    return unbase64("V00CAAAAAAAAAAAACAcCAAQCfIOAgM4HgDIIgAECgIB8gwDofAAogwIBAgdNYWluIFJkCkFsbMOpZSDmoZw=") as ByteArray;
}

function streetFix(path as Footpath,x as Number,y as Number) as Void {
    path.locate(-y/111195.0d,x/111195.0d,true);
}

(:test)
function streetVersions(logger as Logger) as Boolean {
    var raw = streetCrossing();
    var named = areaFrom(raw);
    if (named == null) { return false; }
    Test.assertEqual(2,named.offsets.size());
    Test.assertEqual("Main Rd",named.nameFor(1));
    Test.assertEqual("Allée 桜",named.nameFor(2));
    Test.assert(named.nameFor(0) == null && named.nameFor(3) == null);
    var old = raw.slice(0,40);
    Test.assert(areaFrom(old) == null);
    old[2] = 1;
    var legacy = areaFrom(old);
    if (legacy == null) { return false; }
    Test.assert(legacy.nameFor(1) == null);
    Test.assertEqual(named.boxes[1],legacy.boxes[1]);
    for (var i = 40; i < raw.size(); i++) {
        Test.assert(areaFrom(raw.slice(0,i)) == null);
    }
    raw[2] = 1;
    Test.assert(areaFrom(raw) == null);
    raw[2] = 3;
    Test.assert(areaFrom(raw) == null);
    raw[2] = 2;
    raw[40] = 0;
    Test.assert(areaFrom(raw) == null);
    raw[40] = 2;
    raw[42] = 3;
    Test.assert(areaFrom(raw) == null);
    raw[42] = 2;
    raw.add(0);
    Test.assert(areaFrom(raw) == null);
    var water = unbase64("V00CAAAAAAAAAAAACAcCAAQCfIOAgM4HgDIIgAMEf4B/gPc3f/7XgAk4f/c3fwEBAAdNYWluIFJk") as ByteArray;
    Test.assert(areaFrom(water) != null);
    water[48] = 1;
    Test.assert(areaFrom(water) == null);
    return true;
}

function streetBytes(name as ByteArray) as ByteArray {
    var raw = streetCrossing().slice(0,52);
    raw[51] = name.size();
    raw.addAll(name);
    return raw;
}

(:test)
function streetUtf8(logger as Logger) as Boolean {
    // Invalid leading byte, incomplete/overlong/surrogate encoding, controls,
    // whitespace-only names and attempts to change label direction.
    var invalid = [ []b, [0x80]b, [0xC0,0xA0]b, [0xC3]b, [0xE0,0x80,0xAF]b,
        [0xED,0xA0,0x80]b, [0xF0,0x80,0x80,0xAF]b, [0xF4,0x90,0x80,0x80]b,
        [0xE3,0x41,0x8F]b, [65,0,66]b, [65,10]b, [65,127]b, [65,0xC2,0x85]b,
        [32,32]b, [0xC2,0xA0]b, [65,0xE2,0x80,0xAE]b, [65,0xE2,0x80,0xA8]b,
        [65,0xE2,0x80,0x8B,66]b, [65,0xE2,0x80,0x8E,66]b, [65,0xE2,0x80,0x8F,66]b,
        [0xE2,0x80,0x8C]b, [32,0xE2,0x80,0x8D,32]b
    ] as Array<ByteArray>;
    for (var i = 0; i < invalid.size(); i++) {
        Test.assert(areaFrom(streetBytes(invalid[i])) == null);
    }
    var full = new [48]b;
    for (var i = 0; i < full.size(); i++) { full[i] = 65; }
    Test.assert(areaFrom(streetBytes(full)) != null);
    full.add(65);
    Test.assert(areaFrom(streetBytes(full)) == null);
    Test.assert(areaFrom(streetBytes([0xF0,0x9F,0x8C,0xB2]b)) != null);
    return true;
}

// Fieldpin preserves ZWNJ and ZWJ in local names. One such label must not
// prevent the other streets and paths in a valid area from being saved.
(:test)
function streetJoiners(logger as Logger) as Boolean {
    var persian = areaFrom(streetBytes([0xD8,0xA8,0xE2,0x80,0x8C,0xD8,0xA8]b));
    var indic = areaFrom(streetBytes([0xE0,0xA4,0x95,0xE0,0xA5,0x8D,0xE2,0x80,0x8D,0xE0,0xA4,0xB7]b));
    if (persian == null || indic == null) { return false; }
    Test.assertEqual("Main Rd",persian.nameFor(1));
    Test.assertEqual("Main Rd",indic.nameFor(1));
    Test.assert(persian.nameFor(2) != null && indic.nameFor(2) != null);
    return true;
}

(:test)
function streetLiveOnly(logger as Logger) as Boolean {
    var map = areaFrom(streetCrossing());
    if (map == null) { return false; }
    var street = new StreetName();
    var path = new Footpath();
    Test.assert(street.current(map,path) == null);
    streetFix(path,50,4);
    Test.assert(street.current(null,path) == null);
    Test.assertEqual("Main Rd",street.current(map,path));
    Test.assertEqual("Main Rd",street.current(map,path));
    path.fix = false;
    Test.assert(street.current(map,path) == null);
    var pin = new StartPin();
    Test.assert(pin.update(path.latitude,path.longitude,100,100,"Estimate",120));
    Test.assert(street.current(map,pin.point) == null);
    streetFix(path,2,42);
    Test.assertEqual("Allée 桜",street.current(map,path));
    // Use the latest fix even when it was too close to add a new breadcrumb.
    streetFix(path,14,42);
    Test.assertEqual("Allée 桜",street.current(map,path));
    var n = path.xs.size();
    streetFix(path,18,42);
    Test.assertEqual(n,path.xs.size());
    Test.assert(street.current(map,path) == null);
    streetFix(path,115,0);
    Test.assertEqual("Main Rd",street.current(map,path));
    streetFix(path,118,0);
    Test.assert(street.current(map,path) == null);
    streetFix(path,1900,0);
    Test.assert(street.current(map,path) == null);
    return true;
}

(:test)
function streetJunctions(logger as Logger) as Boolean {
    var raw = streetCrossing();
    var map = areaFrom(raw);
    var street = new StreetName();
    var path = new Footpath();
    streetFix(path,2,4);
    Test.assert(street.current(map,path) == null);
    streetFix(path,0,0);
    Test.assert(street.current(map,path) == null);
    // Two pieces of the same labeled path do not make a junction.
    raw[42] = 1;
    Test.assertEqual("Main Rd",street.current(areaFrom(raw),path));
    // Keep a different unnamed path in the ambiguity check.
    raw[42] = 0;
    var unnamed = areaFrom(raw);
    Test.assert(street.current(unnamed,path) == null);
    streetFix(path,1,12);
    Test.assert(street.current(unnamed,path) == null);
    streetFix(path,24,0);
    Test.assertEqual("Main Rd",street.current(unnamed,path));
    // A new region can reuse the same id and center with a different name.
    raw[44] = 82;
    Test.assertEqual("Rain Rd",street.current(areaFrom(raw),path));
    return true;
}

(:test)
function streetProjection(logger as Logger) as Boolean {
    var street = new StreetName();
    var path = new Footpath();
    var map = areaFrom(unbase64("V00CAAAAAACclLoKCAcBAAQCfIOAgM4HgDIIgAEBB01haW4gUmQ="));
    path.locate(0.0d,-179.9993d,true);
    Test.assertEqual("Main Rd",street.current(map,path));
    // A duplicate vertex and a bend must not affect segment projection.
    path = new Footpath();
    map = areaFrom(unbase64("V00CAAAAAAAAAAAACAcBAAEEfoF+guqnfuqnfhZogRZ4ggEBBFBhdGg="));
    streetFix(path,0,4);
    Test.assertEqual("Path",street.current(map,path));
    streetFix(path,44,70);
    Test.assertEqual("Path",street.current(map,path));
    streetFix(path,-30,30);
    Test.assert(street.current(map,path) == null);
    return true;
}

// Fill the full WM2 budget with 740 three-point streets and 255 labels.
// One road crosses the origin, the others form a deliberately ambiguous pile.
function streetMaximum() as ByteArray {
    var b = new [24300]b;
    var head = [87,77,2,0,0,0,0,0,0,0,0,0,8,7,228,2]b;
    var at = 0;
    for (; at < 16; at++) { b[at] = head[at]; }
    var row = [4,3,124,131,128,128,206,7,128,0,8,128,50,8,128]b;
    for (var i = 0; i < 740; i++) {
        if (i == 1) {
            row[4] = 160;
            row[5] = 160;
            row[8] = 160;
            row[11] = 160;
            row[14] = 160;
        }
        for (var j = 0; j < 15; j++) { b[at+j] = row[j]; }
        at += 15;
    }
    b[at] = 255;
    at++;
    for (var i = 0; i < 740; i++) { b[at+i] = i == 0 ? 255 : 1+i%254; }
    at += 740;
    for (var i = 1; i <= 255; i++) {
        var length = i <= 253 ? 48 : 22;
        b[at] = length;
        at++;
        for (var j = 0; j < length; j++) { b[at+j] = 65+i%26; }
        at += length;
    }
    Test.assertEqual(b.size(),at);
    return b;
}

(:test)
function streetBudget(logger as Logger) as Boolean {
    var b = streetMaximum();
    var before = System.getSystemStats().usedMemory;
    var start = System.getTimer();
    var map = areaFrom(b);
    var parsed = System.getTimer();
    if (map == null) { return false; }
    Test.assertEqual(740,map.offsets.size());
    var path = new Footpath();
    streetFix(path,0,0);
    var street = new StreetName();
    var lookup = System.getTimer();
    var name = street.current(map,path);
    var first = System.getTimer();
    if (name == null) { return false; }
    Test.assertEqual(22,name.length());
    Test.assertEqual("VVVVVVVVVVVVVVVVVVVVVV",name);
    Test.assertEqual(name,map.nameFor(255));
    for (var i = 0; i < 32; i++) { street.current(map,path); }
    var repeat = System.getTimer();
    var stats = System.getSystemStats();
    System.println("WM2 synthetic parseMs="+(parsed-start)+" firstMs="+(first-lookup)+
        " repeat32Ms="+(repeat-first)+" heapDeltaAfterBytes="+(stats.usedMemory-before)+
        " heapUsed="+stats.usedMemory+" heapTotal="+stats.totalMemory);
    streetFix(path,0,1024);
    Test.assert(street.current(map,path) == null);
    streetFix(path,0,0);
    Test.assertEqual(name,street.current(map,path));
    return true;
}
