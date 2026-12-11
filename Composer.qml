pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons
import "Icons.js" as Icons
import "Shortcuts.js" as Shortcuts

// The message box as chatgpt.com draws it: a pill holding a button to add
// files, the text and a round button to send. With files added, it grows:
// their tiles on top, the text under them, the buttons along the bottom.
Rectangle {
  id: root

  // The bar widget: its state, and what the box's keys and buttons do.
  required property var widget
  required property var strings
  // The conversation above, for Ctrl+C to copy what is selected in it.
  property var conversation: null
  // Where the text is written: the panel gives it the keyboard.
  readonly property alias field: field
  readonly property bool scrolling: editor.contentHeight > editor.height

  readonly property real buttonSize: Style.space(26)
  readonly property real pad: Style.space(5)
  readonly property bool expanded: widget.attachments.length > 0
  // The files added show as tiles this size.
  readonly property real tileSize: Math.max(Style.space(32), Math.min(Style.space(64),
    maxHeight - Style.space(9) - buttonSize - pad - Style.space(34)))
  function fileUrl(path) { return "file://" + String(path).split("/").map(encodeURIComponent).join("/") }

  required property real maxHeight
  readonly property real extra: expanded ? tray.y + tray.height + buttonSize + pad : 0
  // Keep at least one line and the send row in view. A tall draft scrolls
  // inside the box, independently of the conversation behind it.
  height: Math.max(buttonSize + pad * 2, extra + editor.height)
  radius: Math.min(height / 2, Style.space(19))
  color: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.09)

  // The files added, in a row of tiles that scrolls sideways: an image shows
  // itself, a file its name.
  ListView {
    id: tray
    visible: root.expanded
    x: Style.space(9)
    y: Style.space(7)
    width: parent.width - x * 2
    height: root.expanded ? root.tileSize + Style.space(2) : 0
    orientation: ListView.Horizontal
    spacing: Style.space(8)
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: root.widget.attachments

    delegate: Item {
      id: tile
      required property var modelData
      readonly property bool pictured: modelData.image && thumb.status !== Image.Error
      width: root.tileSize + Style.space(2)
      height: tray.height
      HoverHandler { id: tileHover }

      ClippingRectangle {
        id: face
        y: Style.space(2)
        width: root.tileSize
        height: width
        radius: Style.space(12)
        color: Commons.Color.popups.background

        Image {
          id: thumb
          anchors.fill: parent
          visible: tile.pictured
          source: tile.modelData.image ? root.fileUrl(tile.modelData.path) : ""
          // Read large enough to cover the square on its short side, on a
          // screen of up to three pixels a point: a wide one read only by its
          // width would come out too low and be blown up.
          sourceSize: Qt.size(Math.ceil(root.tileSize * 3), Math.ceil(root.tileSize * 3))
          fillMode: Image.PreserveAspectCrop
          smooth: true
          mipmap: true
          asynchronous: true
        }

        // A file: a page, and its name along the bottom.
        PathIcon {
          visible: !tile.pictured && tile.modelData.state !== "failed"
          anchors.horizontalCenter: parent.horizontalCenter
          y: Math.round(parent.height * 0.3 - height / 2)
          size: Style.space(16)
          tint: Commons.Color.popups.text
          path: Icons.document
        }
        Text {
          id: fileName
          visible: !tile.pictured
          x: Style.space(7)
          width: parent.width - x * 2
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(7)
          elide: Text.ElideMiddle
          textFormat: Text.PlainText
          text: tile.modelData.name
          color: Commons.Color.popups.text
          font.family: Qt.application.font.family
          font.pixelSize: Style.font.caption
        }

        // Still going in: dimmed, with a spinner.
        Rectangle {
          anchors.fill: parent
          visible: tile.modelData.state === "uploading"
          color: Util.alpha(Commons.Color.popups.background, 0.55)
          DotSpinner { anchors.centerIn: parent; running: parent.visible; tint: Commons.Color.popups.text }
        }
      }

      // Its edge, stronger under the pointer.
      Rectangle {
        y: face.y
        width: face.width
        height: face.height
        radius: face.radius
        color: tileHover.hovered ? Util.alpha(Commons.Color.popups.text, 0.05) : "transparent"
        border.width: 1
        border.color: Util.alpha(Commons.Color.popups.text, tileHover.hovered ? 0.25 : 0.12)
      }

      // A session refusal leaves the file here for an explicit retry.
      Rectangle {
        x: face.x
        y: face.y
        width: face.width
        height: tile.pictured ? face.height : Math.round(face.height * 0.65)
        radius: face.radius
        visible: tile.modelData.state === "failed"
        color: Util.alpha(face.color, 0.85)
        Accessible.role: Accessible.Button
        Accessible.name: retryLabel.text + " " + tile.modelData.name
        Accessible.onPressAction: retryUpload()
        function retryUpload() {
          root.widget.engage()
          if (root.widget.service) root.widget.service.retryUpload(tile.modelData.key)
        }
        Text {
          id: retryLabel
          anchors.centerIn: parent
          width: parent.width - Style.space(4)
          horizontalAlignment: Text.AlignHCenter
          font.pixelSize: fileName.font.pixelSize
          fontSizeMode: Text.HorizontalFit
          minimumPixelSize: Style.space(8)
          color: fileName.color
          text: root.strings.t("retryFile")
        }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: parent.retryUpload()
        }
      }

      // A little round button on its corner takes it out.
      Rectangle {
        x: face.width - width + Style.space(2)
        y: 0
        width: Style.space(16)
        height: width
        radius: width / 2
        color: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.16)
        opacity: tileHover.hovered ? 1 : 0
        PathIcon {
          anchors.centerIn: parent
          size: Style.space(12)
          tint: Commons.Color.popups.text
          path: Icons.xmark
        }
        MouseArea {
          anchors.fill: parent
          enabled: parent.opacity > 0
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            root.widget.engage()
            if (root.widget.service) root.widget.service.detach(tile.modelData.key)
            field.forceActiveFocus()
          }
        }
        Accessible.role: Accessible.Button
        Accessible.name: root.strings.t("removeFile").arg(tile.modelData.name)
      }
    }
  }

  // The "+" opens the menu of what can be added.
  Rectangle {
    id: plusButton
    x: root.pad
    anchors.bottom: parent.bottom
    anchors.bottomMargin: root.pad
    width: root.buttonSize
    height: width
    radius: width / 2
    color: plusArea.containsMouse || root.widget.addMenuOpen
      ? Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent) : "transparent"
    PathIcon {
      anchors.centerIn: parent
      size: Style.space(18)
      box: 20
      tint: Commons.Color.popups.text
      path: Icons.plus
    }
    MouseArea {
      id: plusArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        root.widget.engage()
        root.widget.toggleAddMenu()
        field.forceActiveFocus()
      }
    }
    Accessible.role: Accessible.Button
    Accessible.name: root.strings.t("addMore")
  }

  Flickable {
    id: editor
    x: root.expanded ? 0 : plusButton.x + plusButton.width
    y: root.expanded ? tray.y + tray.height : Math.round((root.height - height) / 2)
    width: (root.expanded ? root.width : sendButton.x) - x
    height: Math.min(field.implicitHeight, Math.max(Style.space(32), root.maxHeight - root.extra))
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.VerticalFlick
    interactive: root.scrolling
    // TextArea tracks the cursor while typing. Resizing the panel or
    // adding a file can shrink the viewport without moving the cursor.
    onHeightChanged: Qt.callLater(ensureCursorVisible)
    function ensureCursorVisible() {
      const cursor = field.cursorRectangle
      const top = cursor.y - field.topPadding
      const bottom = cursor.y + cursor.height + field.bottomPadding
      if (top < contentY) contentY = Math.max(0, top)
      else if (bottom > contentY + height) contentY = Math.max(0, bottom - height)
    }
    TextArea.flickable: TextArea {
      id: field
      wrapMode: TextEdit.Wrap
      textFormat: TextEdit.PlainText
      readOnly: root.widget.phase === "sending"
      placeholderText: root.widget.phase === "recording" || root.widget.phase === "landing"
        ? root.strings.t("listening") : root.strings.t("message")
      placeholderTextColor: root.widget.faint
      color: Commons.Color.popups.text
      selectionColor: Style.selectionFillFor(Commons.Color.popups.text, Commons.Color.accent)
      selectedTextColor: Commons.Color.popups.text
      font.family: Qt.application.font.family
      font.pixelSize: Style.font.subtitle
      leftPadding: root.expanded ? Style.space(14) : Style.space(6)
      rightPadding: Style.space(6)
      topPadding: Style.space(8)
      bottomPadding: Style.space(8)
      background: null
      onTextChanged: {
        if (root.widget.phase === "landing") root.widget.heard(text)
        else if (root.widget.service) root.widget.service.setDraft(text)
      }
      onPressed: root.widget.engage()
      // Opened by a reply, the panel leaves the keyboard where it was: the box
      // has the focus within the panel, but shows no cursor until it is
      // clicked.
      onCursorVisibleChanged: if (root.widget.quiet && cursorVisible) cursorVisible = false
      Connections {
        target: root.widget
        function onQuietChanged() { field.cursorVisible = !root.widget.quiet && field.activeFocus }
      }
      Keys.onPressed: function(event) {
        var widget = root.widget
        // The menu of what can be added takes the arrows, Enter and Escape
        // while it is open.
        if (widget.addMenuOpen) {
          if (event.key === Qt.Key_Escape) {
            widget.addMenuOpen = false
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
            widget.addChoice = event.key === Qt.Key_Down ? (widget.addChoice + 1) % 2
              : widget.addChoice <= 0 ? 1 : widget.addChoice - 1
            event.accepted = true
            return
          }
          if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && widget.addChoice >= 0) {
            widget.chooseAdd(widget.addChoice)
            event.accepted = true
            return
          }
        }
        if (Shortcuts.isSettings(event)) {
          widget.engage()
          widget.toggleSettings()
          event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
          widget.close()
          event.accepted = true
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
          widget.submit()
          event.accepted = true
        } else if (event.matches(StandardKey.Copy) && field.selectedText === ""
            && root.conversation && root.conversation.copySelection()) {
          // What is selected in a bubble, the box holding the keyboard.
          event.accepted = true
        } else if (Shortcuts.isTerminalPaste(event)) {
          field.paste()
          event.accepted = true
        }
      }
    }
  }

  Rectangle {
    id: sendButton
    // During a dictation it ends it and sends what was said. Offline, or
    // while files are still going in, it stays off otherwise.
    readonly property var service: root.widget.service
    readonly property bool ready: root.widget.phase === "recording"
      || (root.widget.phase === "" && (/\S/.test(field.text) || root.widget.attachments.length > 0)
        && !(service && (service.offline || service.uploading || service.uploadFailed)))
    anchors.right: parent.right
    anchors.rightMargin: Style.space(5)
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Style.space(5)
    width: root.buttonSize
    height: root.buttonSize
    radius: width / 2
    // With nothing to send it keeps its color, only fainter.
    color: ready ? Commons.Color.accent : Util.mix(root.color, Commons.Color.accent, 0.4)
    scale: sendArea.pressed && ready ? 0.94 : 1
    Behavior on scale {
      NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "\u{F005D}"
      color: Commons.Color.popups.background
      font.family: Style.font.family
      font.pixelSize: Style.font.title
    }
    MouseArea {
      id: sendArea
      anchors.fill: parent
      cursorShape: sendButton.ready ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: {
        root.widget.engage()
        root.widget.submit()
        field.forceActiveFocus()
      }
    }
  }
}
