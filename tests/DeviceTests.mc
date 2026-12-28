import Toybox.Graphics;
import Toybox.Lang;
import Toybox.StringUtil;
import Toybox.Test;
import Toybox.WatchUi;

// Never show this view or start its receiver. The key path can exercise
// nested navigation without an active GPS, network or paired phone.
(:test)
function buttonMenuNavigation(logger as Logger) as Boolean {
    var view = new NearbyView();
    view.buttonsOnly = true;
    Test.assert(view.key(WatchUi.KEY_ENTER));
    Test.assertEqual(SAVE_MAP,view.keyChoice());
    Test.assert(view.key(WatchUi.KEY_DOWN));
    Test.assertEqual(ROUTES,view.keyChoice());
    Test.assert(view.key(WatchUi.KEY_UP));
    Test.assert(view.key(WatchUi.KEY_UP));
    Test.assertEqual(ATTRIBUTION,view.keyChoice());
    Test.assert(view.key(WatchUi.KEY_ENTER));
    Test.assert(view.keyChoice() == null);
    Test.assert(view.key(WatchUi.KEY_ESC));
    Test.assertEqual(ATTRIBUTION,view.keyChoice());
    Test.assert(view.key(WatchUi.KEY_DOWN));
    Test.assertEqual(SAVE_MAP,view.keyChoice());
    Test.assert(view.key(WatchUi.KEY_ESC));
    Test.assert(view.keyChoice() == null);
    view.buttonsOnly = false;
    Test.assert(view.key(WatchUi.KEY_ENTER));
    Test.assert(view.keyChoice() == null);
    Test.assert(view.key(WatchUi.KEY_MENU));
    Test.assertEqual(SAVE_MAP,view.keyChoice());
    // A tap below the top-aligned square must not dismiss the menu.
    view.tap(195,392);
    Test.assertEqual(SAVE_MAP,view.keyChoice());
    return true;
}

(:test)
function squareMapOnTallDisplay(logger as Logger) as Boolean {
    var area = areaFrom(unbase64("V00BAAAAAAAAAAAACAcBAAIEeYZ5hpxHhpzHeWTIeWRIhg=="));
    if (area == null) { return false; }
    var canvas = mapTestSurface(218,258);
    var trail = new Footpath();
    var map = new NorthMap();
    map.square = true;
    // At this zoom the road's bounds surround the bezel but its segments
    // lie outside the square viewport. A workout uses the entire field.
    map.draw(canvas.getDc(),trail,area,1);
    Test.assert(map.empty);
    map.square = false;
    map.draw(canvas.getDc(),trail,area,1);
    Test.assert(!map.empty);
    map.discard();
    return true;
}

(:test)
function fixedMapTransfer(logger as Logger) as Boolean {
    var transfer = new Transfer();
    var total = CHUNK_BYTES+19;
    var payload = new [total]b;
    for (var i = 0; i < total; i++) { payload[i] = i%251; }
    Test.assert(transfer.areaOffer({"op"=>"offer","sid"=>3,"n"=>2,"bytes"=>total,"hash"=>checksum(payload)}));
    var original = transfer.data;
    Test.assertEqual(total,original.size());
    for (var part = 0; part < 2; part++) {
        var bytes = payload.slice(part*CHUNK_BYTES,part == 0 ? CHUNK_BYTES : total);
        var text = StringUtil.convertEncodedString(bytes,{
            :fromRepresentation=>StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation=>StringUtil.REPRESENTATION_STRING_BASE64
        }) as String;
        Test.assert(!transfer.complete());
        Test.assert(transfer.append({"op"=>"part","sid"=>3,"i"=>part,"data"=>text}));
        Test.assert(transfer.data == original);
    }
    Test.assert(transfer.complete());
    Test.assertEqual(payload[CHUNK_BYTES],original[CHUNK_BYTES]);
    Test.assertEqual(payload[total-1],original[total-1]);
    return true;
}

// CIQ 3 uses regular heap bitmaps for the offscreen display in these tests.
function mapTestSurface(w as Number, h as Number) as Graphics.BufferedBitmap {
    if (Graphics has :createBufferedBitmap) {
        var ref = Graphics.createBufferedBitmap({:width=>w,:height=>h});
        if (ref has :get) { return ref.get() as Graphics.BufferedBitmap; }
    }
    return new Graphics.BufferedBitmap({:width=>w,:height=>h});
}

(:test)
function signedMapCoordinates(logger as Logger) as Boolean {
    Test.assertEqual(-1,mapCoordinate([255,255,255,255]b,0));
    Test.assertEqual(180000000,mapCoordinate([0,0,149,186,10]b,1));
    Test.assertEqual(-180000000,mapCoordinate([0,0,0,107,69,245]b,2));
    return true;
}
