import Toybox.Lang;

class Transfer {
    var id as Number = 0;
    var pieces as Number = 0;
    var received as Number = 0;
    var count as Number = 0;
    var expected as String = "";
    var data as ByteArray = []b;

    function offer(message as Reply) as Boolean { return begin(message,MAX_BYTES); }

    function areaOffer(message as Reply) as Boolean { return begin(message,MAX_AREA_BYTES); }

    private function begin(message as Reply, limit as Number) as Boolean {
        var sid = integer(message["sid"]);
        var partCount = integer(message["n"]);
        var byteCount = integer(message["bytes"]);
        var hash = message["hash"];
        if (!"offer".equals(message["op"]) || sid == null || sid <= 0 || partCount == null ||
            byteCount == null || byteCount < 28 || byteCount > limit ||
            partCount != (byteCount+CHUNK_BYTES-1)/CHUNK_BYTES || !(hash instanceof String) ||
            hash.length() != 44 || id != 0) { return false; }
        id = sid;
        pieces = partCount;
        count = byteCount;
        // Allocate once. Appending each 900-byte part can otherwise leave
        // two nearly complete maps live during a resize on a small field.
        data = new [byteCount]b;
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
        var start = received*CHUNK_BYTES;
        var buffer = data;
        for (var i = 0; i < size; i++) { buffer[start+i] = bytes[i]; }
        received++;
        return true;
    }

    function complete() as Boolean {
        return id > 0 && received == pieces && data.size() == count && expected.equals(checksum(data));
    }
}
