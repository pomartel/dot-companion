import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The menu under the Dot's name: open it in ChatGPT, or the settings.
BorderSurface {
  id: root

  required property var widget
  required property var strings

  width: Math.max(Style.space(150), Math.max(openRow.contentWidth, settingsRow.contentWidth)) + padding * 2
  height: rows.implicitHeight + padding * 2
  radius: Style.cornerRadius
  color: Commons.Color.popups.background
  borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
  padding: Style.spacing.sm

  Column {
    id: rows
    x: root.contentLeftInset
    y: root.contentTopInset
    width: root.width - root.contentLeftInset - root.contentRightInset
    PopupMenuRow {
      id: openRow
      text: root.strings.t("open")
      onTriggered: {
        root.widget.menuOpen = false
        if (root.widget.service) root.widget.service.openDot()
        root.widget.close()
      }
    }
    PopupMenuRow {
      id: settingsRow
      // In the settings, the same row leads back.
      text: root.strings.t(root.widget.settingsOpen ? "back" : "settings")
      onTriggered: root.widget.toggleSettings()
    }
  }
}
