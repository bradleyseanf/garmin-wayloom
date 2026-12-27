import Toybox.Application.Storage;
import Toybox.Lang;

const SLOT_COUNT = 3;

function stored(slot as Number) as ByteArray? {
    if (slot < 1 || slot > SLOT_COUNT) { return null; }
    var value = Storage.getValue(slot);
    if (value instanceof ByteArray) { return value; }
    return null;
}

function emptySlot() as Number {
    for (var n = 1; n <= SLOT_COUNT; n++) {
        if (Storage.getValue(n) == null) { return n; }
    }
    return -1;
}
