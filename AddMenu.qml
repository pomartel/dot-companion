import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Icons.js" as Icons

// Over the message box, as chatgpt.com opens it from its "+": what can be
// added to the message. The arrow keys move `widget.addChoice` from the box.
Rectangle {
  id: root

  required property var widget
  required property var strings

  height: rows.implicitHeight + Style.space(6) * 2
  radius: Style.space(16)
  color: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.14)
  border.width: 1
  border.color: Util.alpha(Commons.Color.popups.text, 0.15)

  Column {
    id: rows
    x: Style.space(6)
    y: Style.space(6)
    width: parent.width - x * 2
    Repeater {
      model: [{icon: Icons.paperclip, label: root.strings.t("addFiles")},
        {icon: Icons.camera, label: root.strings.t("screenshot")}]
      Rectangle {
        id: row
        required property var modelData
        required property int index
        width: rows.width
        height: Style.space(32)
        radius: Style.space(10)
        color: root.widget.addChoice === index ? Util.alpha(Commons.Color.popups.text, 0.1) : "transparent"
        Row {
          x: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(10)
          PathIcon {
            anchors.verticalCenter: parent.verticalCenter
            size: Style.space(16)
            tint: Commons.Color.popups.text
            path: row.modelData.icon
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: row.modelData.label
            color: Commons.Color.popups.text
            font.family: Qt.application.font.family
            font.pixelSize: Style.font.body
          }
        }
        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: root.widget.addChoice = row.index
          onClicked: root.widget.chooseAdd(row.index)
        }
      }
    }
  }
}
