import Toybox.Application.Storage;
import Toybox.Lang;

const SLOT_COUNT = 3;

function stored(slot as Number) as ByteArray? {
    if (slot == 0) { return exampleBytes(); }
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

class Transfer {
    var id as Number = 0;
    var pieces as Number = 0;
    var received as Number = 0;
    var count as Number = 0;
    var expected as String = "";
    var data as ByteArray = []b;

    function offer(message as Reply) as Boolean {
        var sid = integer(message["sid"]);
        var partCount = integer(message["n"]);
        var byteCount = integer(message["bytes"]);
        var hash = message["hash"];
        if (!"offer".equals(message["op"]) || sid == null || sid <= 0 || partCount == null ||
            byteCount == null || byteCount < 28 || byteCount > MAX_BYTES ||
            partCount != (byteCount+CHUNK_BYTES-1)/CHUNK_BYTES || !(hash instanceof String) ||
            hash.length() != 44 || id != 0) { return false; }
        id = sid;
        pieces = partCount;
        count = byteCount;
        expected = hash;
        return true;
    }

    function append(message as Reply) as Boolean {
        var text = message["data"];
        if (id == 0 || received >= pieces || !"part".equals(message["op"]) ||
            integer(message["sid"]) != id || integer(message["i"]) != received ||
            !(text instanceof String) || text.length() > 1200) { return false; }
        var bytes = unbase64(text);
        var size = received == pieces-1 ? count-received*CHUNK_BYTES : CHUNK_BYTES;
        if (bytes == null || bytes.size() != size) { return false; }
        data.addAll(bytes);
        received++;
        return true;
    }

    function complete() as Boolean {
        return id > 0 && received == pieces && data.size() == count && expected.equals(checksum(data));
    }
}
