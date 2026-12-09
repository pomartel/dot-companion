import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui as UI

// The widget's settings, written to its shell.json entry as they change.
ColumnLayout {
  id: root

  // The bar widget: what it is set up with, and `save` to change it.
  required property var widget
  required property var strings
  readonly property color faint: widget.faint
  spacing: Style.space(8)

  component Heading: Text {
    Layout.fillWidth: true
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.bold: true
  }
  component Name: Text {
    Layout.fillWidth: true
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }
  component Detail: Text {
    Layout.fillWidth: true
    textFormat: Text.PlainText
    color: root.faint
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.WordWrap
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
    UI.NumberField {
      value: root.widget.panelWidth
      from: 360; to: 1000; stepSize: 20
      foreground: Commons.Color.popups.text
      onModified: function(value) { root.widget.save({panelWidth: value}) }
    }
  }
  RowLayout {
    Layout.fillWidth: true
    Name { text: root.strings.t("settingsHeight") }
    UI.NumberField {
      value: root.widget.panelHeight
      from: 280; to: 1200; stepSize: 20
      foreground: Commons.Color.popups.text
      onModified: function(value) { root.widget.save({panelHeight: value}) }
    }
  }
  Detail { text: root.strings.t("settingsSizeDetail") }
  RowLayout {
    Layout.fillWidth: true
    Layout.topMargin: Style.space(6)
    Name { text: root.strings.t("settingsLanguage") }
    UI.Dropdown {
      Layout.preferredWidth: Style.space(170)
      showLabel: false
      value: String(root.widget.setting("language", "") || "")
      options: [{value: "", label: root.strings.t("settingsLanguageOmarchy")},
        {value: "en", label: "English"}, {value: "fr", label: "Français"}]
      onChanged: function(value) { root.widget.save({language: value || null}) }
    }
  }
  RowLayout {
    Layout.fillWidth: true
    Name { text: root.strings.t("settingsBarIcon") }
    UI.Dropdown {
      Layout.preferredWidth: Style.space(170)
      showLabel: false
      value: root.widget.petOnBar ? "pet" : ""
      options: [{value: "", label: root.strings.t("settingsBarIconCloud")},
        {value: "pet", label: root.strings.t("settingsBarIconPet")}]
      onChanged: function(value) { root.widget.save({barIcon: value || null}) }
    }
  }
  Detail { text: root.strings.t("settingsBarIconDetail") }

  Rule {}

  Heading { text: root.strings.t("settingsReplies") }
  RowLayout {
    Layout.fillWidth: true
    Name { text: root.strings.t("settingsReplyShows") }
    UI.Dropdown {
      Layout.preferredWidth: Style.space(170)
      showLabel: false
      value: root.widget.replyNotifications
      options: [{value: "plugin", label: root.strings.t("settingsReplyPanel")},
        {value: "system", label: root.strings.t("settingsReplySystem")},
        {value: "off", label: root.strings.t("settingsReplyOff")}]
      onChanged: function(value) { root.widget.save({replyNotifications: value === "plugin" ? null : value}) }
    }
  }
  RowLayout {
    Layout.fillWidth: true
    enabled: root.widget.replyNotifications !== "off"
    opacity: enabled ? 1 : 0.4
    Name { text: root.strings.t("settingsReplyTimeout") }
    UI.NumberField {
      value: root.widget.replyTimeout
      from: 0; to: 600; stepSize: 1
      foreground: Commons.Color.popups.text
      onModified: function(value) { root.widget.save({replyTimeout: value}) }
    }
  }
  Detail { text: root.strings.t("settingsReplyDetail") }
}
