import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

// After the Dot in the ChatGPT iPhone widget: a puffy cloud of eight round
// lobes in one color, its two smiling eyes cut out high and wide apart.
Item {
  id: root
  property color color: Commons.Color.foreground

  readonly property string cloud: "M153.24 80A38 38 0 0 1 131.79 131.79A38 38 0 0 1 80 153.24A38 38 0 0 1 28.21 131.79A38 38 0 0 1 6.76 80A38 38 0 0 1 28.21 28.21A38 38 0 0 1 80 6.76A38 38 0 0 1 131.79 28.21A38 38 0 0 1 153.24 80ZM32.67 62A21.5 21.5 0 0 1 71.43 57.93A7.5 7.5 0 0 1 58.57 65.65A6.5 6.5 0 0 0 46.85 66.88A7.5 7.5 0 0 1 32.67 62ZM88.57 54.93A21.5 21.5 0 0 1 127.33 59A7.5 7.5 0 0 1 113.15 63.88A6.5 6.5 0 0 0 101.43 62.65A7.5 7.5 0 0 1 88.57 54.93Z"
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
