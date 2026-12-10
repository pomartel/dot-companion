import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

// After the Dots icon from chatgpt.com: a cloud of six round lobes in one color,
// its two smiling eyes cut out, thick enough to read at bar size.
Item {
  id: root
  property color color: Commons.Color.foreground

  readonly property string cloud: "M139.57 80A30 30 0 0 1 109.78 131.59A30 30 0 0 1 50.22 131.59A30 30 0 0 1 20.43 80A30 30 0 0 1 50.22 28.41A30 30 0 0 1 109.78 28.41A30 30 0 0 1 139.57 80ZM37.33 74.48A22 22 0 0 1 78.67 74.48A8 8 0 0 1 63.64 79.95A6 6 0 0 0 52.36 79.95A8 8 0 0 1 37.33 74.48ZM81.33 68.48A22 22 0 0 1 122.67 68.48A8 8 0 0 1 107.64 73.95A6 6 0 0 0 96.36 73.95A8 8 0 0 1 81.33 68.48Z"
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
      PathSvg { path: root.cloud }
    }
  }
}
