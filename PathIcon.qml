import QtQuick
import QtQuick.Shapes

// One of the pictures in Icons.js, `size` wide, from its `box`-wide square.
Item {
  id: root
  property string path: ""
  property color tint: "black"
  property real size: 16
  property real box: 16
  width: size
  height: size

  Shape {
    width: root.box
    height: root.box
    anchors.centerIn: parent
    scale: root.size / root.box
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      fillColor: root.tint
      fillRule: ShapePath.OddEvenFill
      strokeWidth: -1
      PathSvg { path: root.path }
    }
  }
}
