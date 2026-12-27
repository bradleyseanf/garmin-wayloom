import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

typedef Reply as Dictionary<String, Object?>;
typedef Fields as Dictionary<Communications.TransmitKeyType, Communications.TransmitType>;

function integer(value as Object?) as Number? {
    if (value instanceof Number) { return value; }
    if (value instanceof Long && value >= -2147483647l && value <= 2147483647l) {
        return value.toNumber();
    }
    return null;
}

function currentReply(packet as Reply, expected as Number, now as Number) as Boolean {
    var t = integer(packet["t"]);
    return expected > 0 && integer(packet["v"]) == 1 && integer(packet["id"]) == expected &&
        t != null && t >= now-30 && t <= now+30 && (packet["op"] instanceof String);
}
