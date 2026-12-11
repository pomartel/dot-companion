import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui as UI
import "Icons.js" as Icons

// The widget's settings, written to its shell.json entry as they change.
ColumnLayout {
  id: root

  // The bar widget: what it is set up with, and `save` to change it.
  required property var widget
  required property var strings
  spacing: Style.space(8)
  // How long a notification stays, the shell's way: 0, or 8 to 30 seconds.
  function notificationSeconds(seconds) {
    return seconds <= 0 ? 0 : Math.max(8, Math.min(30, seconds))
  }

  // Every control is as wide as the others.
  readonly property real controlWidth: Style.space(210)

  component Heading: Text {
    Layout.fillWidth: true
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.bold: true
  }
  // A setting's label, centred on its control's height.
  component Name: Text {
    Layout.fillWidth: true
    Layout.fillHeight: true
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }
  component Rule: Rectangle {
    Layout.fillWidth: true
    Layout.topMargin: Style.space(6)
    Layout.bottomMargin: Style.space(6)
    implicitHeight: 1
    color: Commons.Color.popups.text
    opacity: 0.12
  }

  Heading { text: root.strings.t("settingsPanel") }
  RowLayout {
    Layout.fillWidth: true
    Name { text: root.strings.t("settingsWidth") }
    SizeControl {
      Layout.preferredWidth: root.controlWidth
      value: root.widget.panelWidth
      from: 360; to: 1000
      onValueModified: root.widget.save({panelWidth: value})
    }
  }
  RowLayout {
    Layout.fillWidth: true
    Name { text: root.strings.t("settingsHeight") }
    SizeControl {
      Layout.preferredWidth: root.controlWidth
      value: root.widget.panelHeight
      from: 280; to: 1200
      onValueModified: root.widget.save({panelHeight: value})
    }
  }
  RowLayout {
    Layout.fillWidth: true
    Name { text: root.strings.t("settingsBarIcon") }
    UI.Dropdown {
      Layout.preferredWidth: root.controlWidth
      showLabel: false
      value: root.widget.petOnBar ? "pet" : ""
      options: [{value: "", label: root.strings.t("settingsBarIconCloud")},
        {value: "pet", label: root.strings.t("settingsBarIconPet")}]
      onChanged: function(value) { root.widget.save({barIcon: value || null}) }
    }
  }

  Rule {}

  Heading { text: root.strings.t("settingsReplies") }
  RowLayout {
    Layout.fillWidth: true
    Name { text: root.strings.t("settingsNotifications") }
    UI.Dropdown {
      Layout.preferredWidth: root.controlWidth
      showLabel: false
      value: root.widget.notifications
      options: [{value: "always", label: root.strings.t("settingsNotifyAlways")},
        {value: "replies", label: root.strings.t("settingsNotifyReplies")},
        {value: "off", label: root.strings.t("settingsNotifyOff")}]
      onChanged: function(value) { root.widget.saveNotifications(value, root.widget.replyIn) }
    }
  }
  RowLayout {
    Layout.fillWidth: true
    enabled: root.widget.notifications !== "off"
    opacity: enabled ? 1 : 0.4
    Name { text: root.strings.t("settingsReplyIn") }
    UI.Dropdown {
      Layout.preferredWidth: root.controlWidth
      showLabel: false
      value: root.widget.replyIn
      options: [{value: "plugin", label: root.strings.t("settingsReplyPanel")},
        {value: "system", label: root.strings.t("settingsReplySystem")}]
      onChanged: function(value) { root.widget.saveNotifications(root.widget.notifications, value) }
    }
  }
  RowLayout {
    Layout.fillWidth: true
    enabled: root.widget.notifications !== "off"
    opacity: enabled ? 1 : 0.4
    Name { text: root.strings.t("settingsReplyTimeout") }
    // A notification stays from 8 to 30 seconds, or until it is closed with
    // 0: the shell shows it no shorter or longer.
    SizeControl {
      id: timeout
      readonly property bool notifying: root.widget.replyIn === "system"
      Layout.preferredWidth: root.controlWidth
      value: notifying ? root.notificationSeconds(root.widget.replyTimeout) : root.widget.replyTimeout
      from: 0; to: notifying ? 30 : 600; stepSize: 1
      // 0 keeps it until it is closed.
      zeroText: root.strings.t("settingsReplyUntilClosed")
      onValueModified: {
        // From 0 up goes to 8, and from 8 down to 0.
        if (notifying && value > 0 && value < 8) value = root.widget.replyTimeout >= 8 ? 0 : 8
        root.widget.save({replyTimeout: value})
      }
    }
  }
  // What the duration takes, which depends on where the reply shows.
  Text {
    Layout.fillWidth: true
    Layout.topMargin: -Style.space(4)
    enabled: root.widget.notifications !== "off"
    opacity: enabled ? 1 : 0.4
    wrapMode: Text.Wrap
    horizontalAlignment: Text.AlignRight
    textFormat: Text.PlainText
    text: root.strings.t(timeout.notifying ? "settingsReplyTimeoutSystem" : "settingsReplyTimeoutPanel")
    color: root.widget.faint
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  // The dictation shortcut, offered only when Omarchy has a dictation.
  readonly property var shortcut: root.widget.service ? root.widget.service.shortcut : null
  readonly property bool held: String(root.widget.setting("dictationShortcutMode", "") || "") === "hold"
  readonly property string dictationShortcut: String(root.widget.setting("dictationShortcut", "") || "")
  // Where the keyboard goes back once a shortcut is recorded.
  property var home: null

  Rule { visible: root.widget.canDictate }

  Heading { visible: root.widget.canDictate; text: root.strings.t("settingsDictation") }
  RowLayout {
    Layout.fillWidth: true
    visible: root.widget.canDictate
    Name { text: root.strings.t("settingsShortcut") }
    ShortcutField {
      id: shortcutField
      Layout.preferredWidth: root.controlWidth - recordButton.width - Style.space(6)
      value: root.dictationShortcut
      manager: root.shortcut
      strings: root.strings
      home: root.home
      foreground: Commons.Color.popups.text
      onPicked: function(shortcut) {
        if (shortcut !== root.dictationShortcut) root.widget.save({dictationShortcut: shortcut || null})
      }
    }
    // Record starts listening for the keys, stop leaves the shortcut as it was.
    UI.Button {
      id: recordButton
      Layout.preferredWidth: shortcutField.height
      Layout.preferredHeight: shortcutField.height
      bordered: true
      foreground: Commons.Color.popups.text
      tooltipText: root.strings.t(shortcutField.recording ? "settingsShortcutStop" : "settingsShortcutRecord")
      onClicked: shortcutField.recording ? shortcutField.done() : shortcutField.forceActiveFocus()
      PathIcon {
        anchors.centerIn: parent
        size: Style.space(12)
        tint: shortcutField.recording ? Commons.Color.popups.text : Commons.Color.urgent
        path: shortcutField.recording ? Icons.stop : Icons.record
      }
      Accessible.name: tooltipText
    }
  }
  RowLayout {
    Layout.fillWidth: true
    visible: root.widget.canDictate
    enabled: root.dictationShortcut !== ""
    opacity: enabled ? 1 : 0.4
    Name { text: root.strings.t("settingsShortcutMode") }
    UI.Dropdown {
      Layout.preferredWidth: root.controlWidth
      showLabel: false
      value: root.held ? "hold" : ""
      options: [{value: "", label: root.strings.t("settingsShortcutToggle")},
        {value: "hold", label: root.strings.t("settingsShortcutHold")}]
      onChanged: function(value) { root.widget.save({dictationShortcutMode: value || null}) }
    }
  }
  // What the field takes, or why the shortcut is not bound.
  Text {
    Layout.fillWidth: true
    Layout.topMargin: -Style.space(4)
    visible: root.widget.canDictate
    wrapMode: Text.Wrap
    horizontalAlignment: Text.AlignRight
    textFormat: Text.PlainText
    readonly property string problem: root.shortcut ? root.shortcut.problem : ""
    text: shortcutField.recording
      ? root.strings.t(shortcutField.refused ? "settingsShortcutInvalid" : "settingsShortcutRecordingHint")
      : problem === "conflict" ? root.strings.t("settingsShortcutTaken").arg(root.shortcut.takenBy || "?")
      : problem === "invalid" ? root.strings.t("settingsShortcutInvalid")
      : problem !== "" ? root.strings.t("settingsShortcutFailed")
      : root.strings.t(root.held ? "settingsShortcutHoldHint" : "settingsShortcutHint")
    color: problem !== "" && !shortcutField.recording || shortcutField.recording && shortcutField.refused
      ? Commons.Color.urgent : root.widget.faint
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }
}
