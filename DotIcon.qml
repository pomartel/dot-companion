import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

// A round cloud with two closed eyes, in one color. Awake, the eyes turn over.
Item {
  id: root
  property color color: Commons.Color.foreground
  property bool awake: false

  readonly property string cloud: "M101.4 30.3A27 27 0 0 1 131.7 60.6A27 27 0 0 1 131.7 103.4A27 27 0 0 1 101.4 133.7A27 27 0 0 1 58.6 133.7A27 27 0 0 1 28.3 103.4A27 27 0 0 1 28.3 60.6A27 27 0 0 1 58.6 30.3A27 27 0 0 1 101.4 30.3Z"
  readonly property string closedEyes: "M38 70A19 19 0 0 0 76 70L65 70A8 8 0 0 1 49 70ZM84 70A19 19 0 0 0 122 70L111 70A8 8 0 0 1 95 70Z"
  readonly property string openEyes: "M38 89A19 19 0 0 1 76 89L65 89A8 8 0 0 0 49 89ZM84 89A19 19 0 0 1 122 89L111 89A8 8 0 0 0 95 89Z"
  implicitWidth: Style.bar.iconCanvas
  implicitHeight: Style.bar.iconCanvas

  Shape {
    width: 160
    height: 160
    transform: Scale { xScale: root.width / 160; yScale: root.height / 160 }
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      fillColor: root.color
      strokeWidth: -1
      fillRule: ShapePath.OddEvenFill
      PathSvg { path: root.cloud + (root.awake ? root.openEyes : root.closedEyes) }
    }
  }
}
