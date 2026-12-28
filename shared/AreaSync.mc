import Toybox.Application.Storage;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

// Same pull protocol in the standalone app and workout data field. The
// manifest IDs, install state and private storage remain separate.
class AreaSync {
    var area as Neighborhood?;
    var estimate as Array<Number>?;
    private var pendingEstimate as Array<Number>?;
    var percent as Number = -1;
    var note as String = "";
    var visible as Boolean = false;
    private var job as Transfer?;
    private var pending as Number = 0;
    private var seq as Number;
    private var sent as Number = 0;
    private var clearAt as Number = 0;
    private var tries as Number = 0;
    private var nextTry as Number = 0;
    private var lastOpen as Number = 0;
    private var manual as Boolean = false;
    private var replace as Boolean = false;
    private var connected as Boolean = false;
    private var retryAt as Number = 0;
    // Fieldpin advertises opt-in only in a correlated area reply. Poll a
    // cached digest at most every two minutes while this map is visible, so
    // a missed areaReady message does not require reopening the iPhone app.
    private var automatic as Boolean = false;
    private var nextDigestCheck as Number = 0;
    // Multiple notifications during one pull need only one digest check.
    // Leave it armed across reset(), including the final storage acknowledgement.
    private var recheck as Boolean = false;

    function initialize() {
        seq = (System.getTimer() & 0x1fffffff) + (Time.now().value()%3600)*1000;
        area = savedArea();
    }

    function phoneOnline() as Boolean { return System.getDeviceSettings().phoneConnected; }
    function clock() as Number { return Time.now().value(); }

    function show() as Void {
        visible = true;
        connected = phoneOnline();
        retryAt = area == null ? clock()+20 : 0;
        Communications.registerForPhoneAppMessages(method(:receive));
        if (clock()-lastOpen >= 30) { start(); }
    }

    function hide() as Void {
        if (recheck || pending != 0 || job != null) { lastOpen = 0; }
        recheck = false;
        visible = false;
        estimate = null;
        Communications.registerForPhoneAppMessages(null);
        reset();
    }

    function start() as Void {
        if (!visible || pending != 0 || job != null) { return; }
        tries = 0;
        lastOpen = clock();
        if (phoneOnline()) {
            recheck = false;
            if (automatic) { nextDigestCheck = lastOpen+120; }
            request();
        }
    }

    function checkPhone(outside as Boolean) as Void {
        if (job != null) { return; }
        if (!phoneOnline()) {
            reset();
            tell("Open Fieldpin");
            return;
        }
        manual = true;
        replace = outside;
        tell("Checking phone");
        // Replace any silent launch check with the explicit map request.
        // Late replies carry the retired id and cannot replace this map.
        if (pending != 0) { pending = 0; }
        start();
    }

    private function reset() as Void {
        manual = false;
        replace = false;
        pendingEstimate = null;
        pending = 0;
        percent = -1;
        job = null;
        nextTry = 0;
        tries = 0;
    }

    private function request() as Void {
        var fields = {} as Fields;
        var transfer = job;
        if (transfer == null) {
            var map = area;
            fields["op"] = "area";
            fields["sid"] = 0;
            // WM2 adds an offline name table. A legacy phone ignores this
            // capability and responds with the same WM1 geometry.
            fields["i"] = 2;
            if (manual) { fields["x"] = 1; }
            if (map != null) { fields["hash"] = map.digest; }
        } else {
            fields["op"] = "apart";
            fields["sid"] = transfer.id;
            fields["i"] = transfer.received;
        }
        send(fields);
    }

    private function send(fields as Fields) as Void {
        seq = seq%1073741822+1;
        pending = seq;
        sent = clock();
        fields["id"] = seq;
        fields["v"] = 1;
        fields["t"] = sent;
        transmit(fields,seq);
    }

    function transmit(fields as Fields, id as Number) as Void {
        try {
            Communications.transmit(fields,null,new MapDelivery(self,id));
        } catch(e) { failed(id); }
    }

    function tick() as Void {
        if (!visible) { return; }
        var now = clock();
        var online = phoneOnline();
        if (online && !connected) { recheck = true; }
        connected = online;
        if (online && retryAt != 0 && now >= retryAt) {
            retryAt = 0;
            start();
        }
        if (pending != 0 && (now < sent || now-sent >= 14)) { failed(pending); }
        if (nextTry != 0 && now >= nextTry) { nextTry = 0; request(); }
        if (online && job == null && pending == 0 &&
            (recheck || (automatic && (now >= nextDigestCheck || now < nextDigestCheck-120)))) { start(); }
        if (clearAt != 0 && now >= clearAt) {
            clearAt = 0;
            note = "";
            WatchUi.requestUpdate();
        }
    }

    private function tell(text as String) as Void {
        note = text;
        clearAt = clock()+4;
        WatchUi.requestUpdate();
    }

    function failed(id as Number) as Void {
        if (!visible || pending == 0 || id != pending) { return; }
        pending = 0;
        if (job != null && tries < 2 && phoneOnline()) {
            tries++;
            nextTry = clock()+1;
            return;
        }
        if (job != null) { tell("Sync paused"); }
        else if (manual) { tell("Open Fieldpin"); }
        reset();
    }

    function receive(msg as Communications.PhoneAppMessage) as Void {
        var raw = msg.data;
        if (raw instanceof Dictionary) { handleReply(raw as Reply); }
    }

    function handleReply(b as Reply) as Void {
        if (!visible) { return; }
        var now = clock();
        if ("areaReady".equals(b["op"])) {
            var stamp = integer(b["t"]);
            if (integer(b["v"]) == 1 && stamp != null && stamp >= now-20 && stamp <= now+8) {
                // A replacement invalidates the old phone session. Do not
                // lose its hint while a part, query or confirmation is in flight.
                recheck = true;
                if (job == null && (pending == 0 || now-sent >= 2)) {
                    pending = 0;
                    start();
                }
            }
            return;
        }
        if (!currentReply(b,pending,now)) { return; }
        pending = 0;
        tries = 0;
        var transfer = job;
        if (transfer == null) {
            // Only a correlated, non-idle initial area response is allowed
            // to start polling. Legacy phones omit the field and keep the
            // existing launch / hint / reconnect behavior.
            if ("current".equals(b["op"]) || "offer".equals(b["op"])) {
                automatic = integer(b["auto"]) == 1;
                nextDigestCheck = automatic ? now+120 : 0;
            } else if ("idle".equals(b["op"])) {
                automatic = false;
                nextDigestCheck = 0;
            }
            if ("idle".equals(b["op"]) || "current".equals(b["op"]) || "stored".equals(b["op"])) {
                if ("current".equals(b["op"]) && area != null) {
                    estimate = mapHint(b["pin"],now);
                    WatchUi.requestUpdate();
                }
                if (manual) {
                    tell("idle".equals(b["op"]) ? "Open Fieldpin Maps" :
                         replace ? "Update on iPhone" : "Up to date");
                }
                reset();
                return;
            }
            transfer = new Transfer();
            if (!transfer.areaOffer(b)) { reset(); tell("Sync paused"); return; }
            pendingEstimate = mapHint(b["pin"],now);
            job = transfer;
        } else if (!transfer.append(b)) {
            reset();
            if (!recheck) { tell("Sync paused"); }
            else { WatchUi.requestUpdate(); }
            return;
        }
        if (transfer.received < transfer.pieces) {
            percent = transfer.received*100/transfer.pieces;
            request();
            WatchUi.requestUpdate();
            return;
        }
        var candidate = transfer.complete() ? areaFrom(transfer.data) : null;
        if (candidate == null) { reset(); tell("Map incomplete"); return; }
        // The candidate owns the bytes until storage readback.
        transfer.data = []b;
        if (!store(candidate)) {
            reset();
            tell("Storage full");
            return;
        }
        retryAt = 0;
        area = candidate;
        estimate = pendingEstimate;
        var accepted = transfer.id;
        reset();
        tell("Map saved");
        send({"op"=>"astored","sid"=>accepted});
    }

    // Keep the old area for rollback. Release the new wire buffer before
    // reading the saved bytes so a 128 KiB field never needs three maps.
    function store(candidate as Neighborhood) as Boolean {
        try { writeArea(candidate.data); } catch(e) { return false; }
        candidate.data = []b;
        try {
            var check = readArea();
            if (check instanceof ByteArray && candidate.digest.equals(checksum(check))) {
                candidate.data = check;
                return true;
            }
        } catch(e) { /* Failed readback needs the same rollback as a bad digest. */ }
        var old = area;
        try { writeArea(old != null ? old.data : null); } catch(e) { return false; }
        return false;
    }

    function readArea() as Object? { return Storage.getValue("nearby"); }

    function writeArea(bytes as ByteArray?) as Void {
        if (bytes != null) { Storage.setValue("nearby",bytes); }
        else { Storage.deleteValue("nearby"); }
    }
}

class MapDelivery extends Communications.ConnectionListener {
    private var owner as AreaSync;
    private var id as Number;
    function initialize(receiver as AreaSync, key as Number) {
        ConnectionListener.initialize();
        owner = receiver;
        id = key;
    }
    function onComplete() as Void {}
    function onError() as Void { owner.failed(id); }
}
