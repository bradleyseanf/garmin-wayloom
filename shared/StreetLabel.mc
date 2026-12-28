import Toybox.Graphics;
import Toybox.Lang;

// Keep the name on one line with enough space for the round bezel.
// Use the system font on scripts outside the bundled Gabarito glyphs.
function drawStreet(dc as Dc,name as String,preferred as Graphics.FontType,
                    compact as Graphics.FontType,y as Number,width as Number,height as Number) as Void {
    var cap = width-28;
    var font = preferred;
    var chars = name.toUtf8Array();
    for (var i = 0; i < chars.size(); i++) {
        if (chars[i] > 126) { font = Graphics.FONT_XTINY; compact = font; break; }
    }
    if (dc.getTextWidthInPixels(name,font) > cap) { font = compact; }
    var text = name;
    if (dc.getTextWidthInPixels(text,font) > cap) {
        var fitted = fitMapLabel(dc,text,font,cap);
        if (fitted == null || fitted.length() == 0) { return; }
        text = fitted;
    }
    var measured = dc.getTextWidthInPixels(text,font);
    if (measured <= 0 || measured > cap) { return; }
    var x = dc.getWidth()/2;
    var w = measured+28;
    dc.setColor(0x030709,Graphics.COLOR_TRANSPARENT);
    dc.fillRoundedRectangle(x-w/2,y-height/2,w,height,height/2);
    dc.setColor(0xF5F7F4,Graphics.COLOR_TRANSPARENT);
    dc.drawText(x,y,font,text,Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
}

// This fallback is only used for oversized labels on CIQ 3.0.
function fitMapLabel(dc as Dc, text as String, font as Graphics.FontType, cap as Number) as String? {
    if (Graphics has :fitTextToArea) {
        return Graphics.fitTextToArea(text,font,cap,dc.getFontHeight(font),true);
    }
    for (var n = text.length()-1; n > 0; n--) {
        var part = text.substring(0,n)+"…";
        if (dc.getTextWidthInPixels(part,font) <= cap) { return part; }
    }
    return null;
}
