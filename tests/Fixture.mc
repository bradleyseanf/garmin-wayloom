import Toybox.Lang;
import Toybox.WatchUi;

// Loaded exclusively by the test jungle.
function exampleBytes() as ByteArray? {
    var resource = WatchUi.loadResource(Rez.JsonData.Reservoir) as Array<Object?>;
    var item = resource[0];
    return item instanceof String ? unbase64(item) : null;
}
