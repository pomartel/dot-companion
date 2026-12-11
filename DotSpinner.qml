import QtQuick
import QtQuick.Shapes
import qs.Commons

Shape {
  required property color tint
  id: spinner
  property bool running: false
  width: Style.space(18)
  height: width
  preferredRendererType: Shape.CurveRenderer
  RotationAnimator on rotation {
    running: spinner.running
    from: 0; to: 360
    duration: 800
    loops: Animation.Infinite
  }
  ShapePath {
    strokeColor: Util.alpha(spinner.tint, 0.25)
    strokeWidth: Style.space(2)
    fillColor: "transparent"
    PathAngleArc { centerX: Style.space(9); centerY: Style.space(9); radiusX: Style.space(8); radiusY: Style.space(8); startAngle: 0; sweepAngle: 360 }
  }
  ShapePath {
    strokeColor: spinner.tint
    strokeWidth: Style.space(2)
    fillColor: "transparent"
    capStyle: ShapePath.RoundCap
    PathAngleArc { centerX: Style.space(9); centerY: Style.space(9); radiusX: Style.space(8); radiusY: Style.space(8); startAngle: -90; sweepAngle: 90 }
  }
}
