import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The top of the panel, over the conversation, which scrolls under it: no
// background, only the Dot centred above its name. The name and the Dot open
// the widget's menu; in the settings, an arrow leads back.
Item {
  id: root

  // The bar widget: its state, and what the header's buttons do.
  required property var widget
  required property var strings
  // The pointer over the card, and the card it is read in: the pet follows
  // it with its eyes.
  property var hover: null
  property Item hoverArea: null
  // The Dot as a Codex pet, for the widget to have it perform.
  readonly property alias pet: pet

  height: badge.y + badge.height
  // Whatever room an avatar leaves around itself, the Dot stands this far from
  // the top, and `figure` is where it ends.
  readonly property real gap: Style.space(8)
  readonly property real figure: pet.shown ? gap + pet.figureBottom - pet.figureTop
    : avatar.ready ? gap + avatar.drawnBottom - avatar.drawnTop : 0
  // Pressed, the Dot and its name give a little, as on chatgpt.com.
  property real pressScale: titleArea.pressed || figureArea.pressed ? 0.95 : 1
  Behavior on pressScale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
  component Give: Scale {
    required property Item target
    origin.x: root.width / 2 - target.x
    origin.y: root.height / 2 - target.y
    xScale: root.pressScale
    yScale: root.pressScale
  }

  Image {
    id: avatar
    readonly property bool ready: status === Image.Ready
    opacity: ready && avatarOpaque.measured && !pet.shown ? 1 : 0
    anchors.horizontalCenter: parent.horizontalCenter
    // Its drawn part, within the square the image is fitted in.
    readonly property real drawnTop: (height - paintedHeight) / 2 + avatarOpaque.bounds.y * paintedHeight
    readonly property real drawnBottom: drawnTop + avatarOpaque.bounds.height * paintedHeight
    y: Math.round(root.gap - drawnTop)
    width: Style.space(44)
    height: Style.space(44)
    // The file keeps its path when the avatar changes.
    source: root.widget.service && root.widget.service.avatar
      ? "file://" + root.widget.service.avatar + "?" + root.widget.service.avatarVersion : ""
    sourceSize: Qt.size(Style.space(88), Style.space(88))
    fillMode: Image.PreserveAspectFit
    asynchronous: true
    cache: false
    transform: Give { target: avatar }
  }
  Opaque {
    id: avatarOpaque
    source: avatar.source
  }
  // A Dot that is a Codex pet moves: it waves when the panel opens, listens to
  // a dictation, works on its answer and cheers when it is in.
  Pet {
    id: pet
    readonly property bool shown: ready && source !== ""
    visible: shown
    opacity: measured ? 1 : 0
    anchors.horizontalCenter: parent.horizontalCenter
    y: Math.round(root.gap - figureTop)
    width: Style.space(60)
    height: implicitHeight
    source: root.widget.service ? root.widget.service.pet : ""
    playing: root.widget.panelOpen
    mood: root.widget.mood
    // Once the pointer has been over it, it follows it anywhere on the card,
    // until a message is sent.
    looking: root.widget.panelOpen && root.widget.petWatching && root.hover !== null && root.hover.hovered
    lookAt: looking ? pet.mapFromItem(root.hoverArea, root.hover.point.position.x, root.hover.point.position.y)
      : Qt.point(0, 0)
    transform: Give { target: pet }
  }
  // The name, in a rounded frame under the Dot, opens the menu.
  Rectangle {
    id: badge
    anchors.horizontalCenter: parent.horizontalCenter
    // As on chatgpt.com, the badge hides only the soles of a pet's feet.
    // Without a figure, it stands as far from the top as the Dot would.
    y: root.figure > 0 ? Math.round(root.figure + (pet.shown ? -Style.space(2) : Style.space(2))) : Math.round(root.gap)
    width: naming.implicitWidth + Style.space(24)
    height: naming.implicitHeight + Style.space(8)
    radius: height / 2
    color: Commons.Color.popups.background
    border.width: 1
    border.color: Util.alpha(Commons.Color.popups.text, titleArea.containsMouse || root.widget.menuOpen ? 0.35 : 0.18)
    transform: Give { target: badge }
    Row {
      id: naming
      anchors.centerIn: parent
      spacing: Style.space(6)
      Text {
        id: title
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.widget.dotName
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
      }
      // On the name's line, whatever its smaller size.
      Text {
        anchors.baseline: title.baseline
        visible: text !== ""
        textFormat: Text.PlainText
        text: root.widget.presence
        color: root.widget.faint
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      // A chevron: the name opens a menu.
      Canvas {
        id: chevron
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(8)
        height: Style.space(5)
        readonly property color tint: Commons.Color.popups.text
        onTintChanged: requestPaint()
        rotation: root.widget.menuOpen ? 180 : 0
        onPaint: {
          var ctx = getContext("2d")
          ctx.reset()
          ctx.strokeStyle = tint
          ctx.lineWidth = Math.max(1.2, width / 6)
          ctx.lineCap = "round"
          ctx.lineJoin = "round"
          ctx.beginPath()
          ctx.moveTo(1, 1)
          ctx.lineTo(width / 2, height - 1)
          ctx.lineTo(width - 1, 1)
          ctx.stroke()
        }
      }
    }
    MouseArea {
      id: titleArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.widget.menuOpen = !root.widget.menuOpen
    }
  }
  // In the settings, a way back to the conversation, level with the Dot.
  Rectangle {
    id: back
    visible: root.widget.settingsOpen
    anchors.left: parent.left
    y: Math.round(root.figure > 0 ? (root.gap + root.figure - height) / 2 : badge.y + (badge.height - height) / 2)
    width: Style.space(28)
    height: width
    radius: width / 2
    color: backArea.containsMouse ? Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent)
      : Commons.Color.popups.background
    border.width: 1
    border.color: Util.alpha(Commons.Color.popups.text, backArea.containsMouse ? 0.35 : 0.18)
    // An arrow pointing back, the other way in a right-to-left language.
    Canvas {
      anchors.centerIn: parent
      width: Style.space(12)
      height: width
      readonly property color tint: Commons.Color.popups.text
      onTintChanged: requestPaint()
      transform: Scale { origin.x: Style.space(6); xScale: Commons.I18n.rightToLeft ? -1 : 1 }
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        ctx.strokeStyle = tint
        ctx.lineWidth = Math.max(1.4, width / 8)
        ctx.lineCap = "round"
        ctx.lineJoin = "round"
        ctx.beginPath()
        ctx.moveTo(width - 1, height / 2)
        ctx.lineTo(1, height / 2)
        ctx.moveTo(width * 0.45, 1.5)
        ctx.lineTo(1, height / 2)
        ctx.lineTo(width * 0.45, height - 1.5)
        ctx.stroke()
      }
    }
    MouseArea {
      id: backArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.widget.toggleSettings()
    }
    PanelToolTip { visible: backArea.containsMouse; text: root.strings.t("back") }
  }
  // The Dot itself opens the same menu.
  MouseArea {
    id: figureArea
    x: Math.round((parent.width - width) / 2)
    y: root.gap
    width: pet.shown ? pet.width : avatar.width
    height: root.figure - root.gap
    visible: root.figure > 0
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.widget.menuOpen = !root.widget.menuOpen
    // The pointer over the Dot catches its eye, as on chatgpt.com.
    onContainsMouseChanged: if (containsMouse) root.widget.petWatching = true
  }
}
