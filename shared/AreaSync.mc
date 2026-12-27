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

    function initialize() {
        seq = (System.getTimer() & 0x1fffffff) + (Time.now().value()%3600)*1000;
        area = savedArea();
    }

    function show() as Void {
        visible = true;
        connected = System.getDeviceSettings().phoneConnected;
        retryAt = area == null ? Time.now().value()+20 : 0;
        Communications.registerForPhoneAppMessages(method(:receive));
        if (Time.now().value()-lastOpen >= 30) { start(); }
    }

    function hide() as Void {
        visible = false;
        estimate = null;
        Communications.registerForPhoneAppMessages(null);
        reset();
    }

    function start() as Void {
        if (!visible || pending != 0 || job != null) { return; }
        tries = 0;
        lastOpen = Time.now().value();
        if (System.getDeviceSettings().phoneConnected) { request(); }
    }

    function checkPhone(outside as Boolean) as Void {
        if (job != null) { return; }
        if (!System.getDeviceSettings().phoneConnected) {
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
        sent = Time.now().value();
        fields["id"] = seq;
        fields["v"] = 1;
        fields["t"] = sent;
        try {
            Communications.transmit(fields,null,new MapDelivery(self,seq));
        } catch(e) { failed(seq); }
    }

    function tick() as Void {
        if (!visible) { return; }
        var now = Time.now().value();
        var online = System.getDeviceSettings().phoneConnected;
        if (online && (!connected || (retryAt != 0 && now >= retryAt))) {
            retryAt = 0;
            start();
        }
        connected = online;
        if (pending != 0 && (now < sent || now-sent >= 14)) { failed(pending); }
        if (nextTry != 0 && now >= nextTry) { nextTry = 0; request(); }
        if (clearAt != 0 && now >= clearAt) {
            clearAt = 0;
            note = "";
            WatchUi.requestUpdate();
        }
    }

    private function tell(text as String) as Void {
        note = text;
        clearAt = Time.now().value()+4;
        WatchUi.requestUpdate();
    }

    function failed(id as Number) as Void {
        if (!visible || pending == 0 || id != pending) { return; }
        pending = 0;
        if (job != null && tries < 2 && System.getDeviceSettings().phoneConnected) {
            tries++;
            nextTry = Time.now().value()+1;
            return;
        }
        if (job != null) { tell("Sync paused"); }
        else if (manual) { tell("Open Fieldpin"); }
        reset();
    }

    function receive(msg as Communications.PhoneAppMessage) as Void {
        var raw = msg.data;
        if (!visible || !(raw instanceof Dictionary)) { return; }
        var b = raw as Reply;
        var now = Time.now().value();
        if ("areaReady".equals(b["op"])) {
            var stamp = integer(b["t"]);
            if (integer(b["v"]) == 1 && stamp != null && stamp >= now-20 && stamp <= now+8 &&
                job == null && (pending == 0 || now-sent >= 2)) {
                pending = 0;
                start();
            }
            return;
        }
        if (!currentReply(b,pending,now)) { return; }
        pending = 0;
        tries = 0;
        var transfer = job;
        if (transfer == null) {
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
            tell("Sync paused");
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
        if (!store(transfer.data,candidate.digest)) {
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

    private function store(bytes as ByteArray, hash as String) as Boolean {
        try {
            Storage.setValue("nearby",bytes);
            var check = Storage.getValue("nearby");
            if (check instanceof ByteArray && hash.equals(checksum(check))) { return true; }
            var old = area;
            if (old != null) { Storage.setValue("nearby",old.data); }
            else { Storage.deleteValue("nearby"); }
        } catch(e) { return false; }
        return false;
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
