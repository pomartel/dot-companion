import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

// A thought: a puffy cloud with two small bubbles trailing from its lower
// left, in one color.
Item {
  id: root
  property color color: Commons.Color.popups.text

  Shape {
    width: 160
    height: 160
    transform: Scale { xScale: root.width / 160; yScale: root.height / 160 }
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      fillColor: root.color
      strokeWidth: -1
      PathSvg {
        path: "M62 26A24 24 0 0 1 104 22A24 24 0 0 1 142 50A24 24 0 0 1 140 94"
          + "A24 24 0 0 1 104 118A24 24 0 0 1 62 120A24 24 0 0 1 30 96"
          + "A24 24 0 0 1 28 52A24 24 0 0 1 62 26Z"
          + "M36 128A11 11 0 1 1 14 128A11 11 0 1 1 36 128Z"
          + "M16 150A6 6 0 1 1 4 150A6 6 0 1 1 16 150Z"
      }
    }
  }
}
