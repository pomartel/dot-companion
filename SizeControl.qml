import QtQuick
import QtQuick.Controls as C
import qs.Commons
import qs.Commons as Commons

// A number, with − and + on each side: the one the Todoist panel uses.
// From OmaTasks for Todoist, Copyright (c) 2026 Carmine Paolino, MIT License.
C.SpinBox {
    id: root
    implicitWidth: Style.space(148)
    // As tall as the shell's other controls, its dropdowns among them.
    implicitHeight: Style.spacing.controlHeight
    stepSize: 20
    editable: true
    leftPadding: down.indicator.width + Style.space(4)
    rightPadding: up.indicator.width + Style.space(4)
    topPadding: 0
    bottomPadding: 0
    font.family: Qt.application.font.family
    font.pixelSize: Style.font.bodySmall
    // Words shown for 0 instead of the number, when it means something else.
    property string zeroText: ""
    // Written the language's way, as SpinBox does unless told otherwise.
    textFromValue: function(value, locale) {
        return value === 0 && zeroText !== "" ? zeroText : Number(value).toLocaleString(locale, "f", 0)
    }
    valueFromText: function(text, locale) {
        if (zeroText !== "" && text.trim().toLowerCase() === zeroText.toLowerCase()) return 0
        var number = NaN
        try { number = Number.fromLocaleString(locale, text) } catch (_) {}
        return isNaN(number) ? value : Math.round(number)
    }
    // Digits and their separators, or those words.
    validator: RegularExpressionValidator {
        regularExpression: new RegExp("^([\\d\\s.,\u00a0\u202f]{0,8}"
            + (root.zeroText ? "|" + root.zeroText.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") : "") + ")$", "i")
    }

    contentItem: TextInput {
        text: root.displayText
        font: root.font
        color: Commons.Color.popups.text
        selectionColor: Commons.Color.accent
        selectedTextColor: Commons.Color.popups.background
        horizontalAlignment: Qt.AlignHCenter
        verticalAlignment: Qt.AlignVCenter
        readOnly: !root.editable
        validator: root.validator
        inputMethodHints: root.zeroText ? Qt.ImhNone : Qt.ImhDigitsOnly
    }
    background: Rectangle {
        color: "transparent"
        radius: Style.cornerRadius
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, root.activeFocus ? 0.6 : 0.25)
    }
    down.indicator: Rectangle {
        width: root.height; height: root.height
        radius: Style.cornerRadius
        color: root.down.pressed || root.down.hovered ? Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent) : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
        Text { textFormat: Text.PlainText; color: Commons.Color.popups.text; font.family: root.font.family; anchors.centerIn: parent; text: "−"; font.pixelSize: Style.space(20); opacity: root.value > root.from ? 1 : 0.3 }
    }
    up.indicator: Rectangle {
        x: root.width - width
        width: root.height; height: root.height
        radius: Style.cornerRadius
        color: root.up.pressed || root.up.hovered ? Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent) : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
        Text { textFormat: Text.PlainText; color: Commons.Color.popups.text; font.family: root.font.family; anchors.centerIn: parent; text: "+"; font.pixelSize: Style.space(20); opacity: root.value < root.to ? 1 : 0.3 }
    }
}
