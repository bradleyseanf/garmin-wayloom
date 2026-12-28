import Toybox.Application;
import Toybox.Activity;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

class WayloomFieldApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }
    function getInitialView() as [Views] or [Views,InputDelegates] {
        return [new WorkoutMap()];
    }
}

class WorkoutMap extends WatchUi.DataField {
    private var sync as AreaSync;
    private var path as Footpath;
    private var renderer as NorthMap;
    private var streetName as StreetName;
    private var meters as Float = 0.0f;
    private var miles as Boolean;
    private var paused as Boolean = false;

    function initialize() {
        DataField.initialize();
        sync = new AreaSync();
        path = new Footpath();
        renderer = new NorthMap();
        streetName = new StreetName();
        miles = System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
    }

    function onShow() as Void { sync.show(); }
    function onHide() as Void { sync.hide(); renderer.discard(); }

    function onTimerReset() as Void {
        path = new Footpath();
        meters = 0.0f;
        paused = false;
    }

    // Garmin owns the recording and its location permission. Never start
    // another GPS service or a duplicate activity from a data field.
    function compute(info as Activity.Info) as Void {
        sync.tick();
        var point = info.currentLocation;
        var quality = info.currentLocationAccuracy;
        var distance = info.elapsedDistance;
        if (distance != null) { meters = distance; }
        paused = info.timerState == Activity.TIMER_STATE_PAUSED;
        if (point != null && (quality == Position.QUALITY_GOOD || quality == Position.QUALITY_USABLE)) {
            var pair = point.toDegrees();
            path.locate(pair[0], pair[1], info.timerState == Activity.TIMER_STATE_ON);
        } else { path.fix = false; }
    }

    private function badge(dc as Dc, text as String, y as Number) as Void {
        var font = Graphics.FONT_XTINY;
        var w = dc.getWidth();
        var h = dc.getHeight();
        var inset = w >= 122 ? 22 : 4;
        var cap = (h >= 205 && w >= 200 ? w*7/10 : w)-inset;
        if (cap < 1) { return; }
        var high = dc.getFontHeight(font)+4;
        // Keep long sync notices inside the bezel. A split data screen
        // can be much narrower than a full-screen map.
        if (dc.getTextWidthInPixels(text,font) > cap) {
            var short = fitMapLabel(dc,text,font,cap);
            if (short == null || short.length() == 0) { return; }
            text = short;
        }
        var wide = dc.getTextWidthInPixels(text,font)+inset;
        var x = w/2;
        dc.setColor(0x061211,Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x-wide/2,y-high/2,wide,high,high/2);
        dc.setColor(0xF5FAF4,Graphics.COLOR_TRANSPARENT);
        dc.drawText(x,y,font,text,Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function onUpdate(dc as Dc) as Void {
        var h = dc.getHeight();
        var w = dc.getWidth();
        if (w < 122 || h < 85) {
            dc.setColor(0xFFFFFF,0x0B1F1C);
            dc.clear();
            badge(dc,path.fix ? measure(meters,miles) : "GPS",h/2);
            return;
        }
        renderer.draw(dc,path,sync.area,0);
        var text = !path.fix ? "Finding GPS" : paused ? "Paused" : measure(meters,miles);
        if (sync.note.length() > 0) { text = sync.note; }
        if (sync.percent >= 0) { text = "Map "+sync.percent.toString()+"%"; }
        if (w < 200 && !path.fix) { text = "GPS"; }
        var full = h >= 205 && w >= 200;
        var large = h >= 354 && w >= 340;
        var inset = large ? 56 : full ? h*15/100 : 24;
        badge(dc,text,h-inset);
        if (full) {
            var label = !path.fix ? "North up" : renderer.outside ? "Outside map" : "GPS ready";
            var y = large ? h-106 : h*71/100;
            var high = large ? 44 : dc.getFontHeight(Graphics.FONT_XTINY)+4;
            if (path.fix && !renderer.outside && y+high+2 <= h-inset) {
                var name = streetName.current(sync.area,path);
                if (name != null) {
                    drawStreet(dc,name,Graphics.FONT_XTINY,Graphics.FONT_XTINY,y,w*7/10,high);
                }
            }
            badge(dc,label,large ? 45 : inset);
        }
    }
}
