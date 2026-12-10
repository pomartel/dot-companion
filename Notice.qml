import QtQuick
import qs.Commons
import qs.Commons as Commons

// A few words in a rounded frame over the conversation: that older messages
// are on their way, or what went wrong, in the urgent color. Longer words
// wrap within `maxWidth`.
Rectangle {
  id: root

  property string text: ""
  property bool urgent: false
  property real maxWidth: Infinity
  readonly property real padding: Style.space(12)

  width: Math.min(label.implicitWidth, maxWidth - padding * 2) + padding * 2
  height: label.height + Style.space(5) * 2
  radius: Math.min(height / 2, Style.space(14))
  color: Commons.Color.popups.background
  border.width: 1
  border.color: urgent ? Util.alpha(Commons.Color.urgent, 0.45) : Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.09)

  Text {
    id: label
    anchors.centerIn: parent
    width: root.width - root.padding * 2
    wrapMode: Text.Wrap
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: root.text
    color: root.urgent ? Commons.Color.urgent : Commons.Color.muted
    font.family: Qt.application.font.family
    font.pixelSize: Style.font.caption
  }
}
