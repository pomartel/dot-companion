import QtQuick
import qs.Commons
import qs.Commons as Commons

// A gear, drawn in one color.
Item {
  id: root
  property color color: Commons.Color.popups.text
  implicitWidth: Style.space(16)
  implicitHeight: Style.space(16)
  onColorChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    onPaint: {
      var c = getContext("2d"), s = width / 24
      c.reset()
      c.scale(s, s)
      c.strokeStyle = root.color
      c.lineWidth = 1.6
      c.lineJoin = "round"
      c.beginPath()
      for (var i = 0; i < 48; i++) {
        var a = i * Math.PI / 24, r = (i % 6 === 0 || i % 6 === 5) ? 7.5 : 10
        if (i === 0) c.moveTo(12 + Math.cos(a) * r, 12 + Math.sin(a) * r)
        else c.lineTo(12 + Math.cos(a) * r, 12 + Math.sin(a) * r)
      }
      c.closePath()
      c.stroke()
      c.beginPath()
      c.arc(12, 12, 3.5, 0, Math.PI * 2)
      c.stroke()
    }
  }
}
