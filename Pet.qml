import QtQuick
import qs.Commons

// The Dot as the Codex pet it is, drawn from the pet's sheet of frames: nine
// rows of up to eight frames, one row for each thing a pet does. It stays in
// `mood` and does an `act` now and then; with animations turned off it holds
// still.
Item {
  id: root

  // The sheet's file.
  property string source: ""
  // What it does for as long as nothing else is asked: "idle", "listening"
  // or "working".
  property string mood: "idle"
  property bool playing: true
  // What it is doing for a moment, or "".
  property string act: ""
  // A point it looks at, in its own coordinates, while `looking`. The sheet
  // chatgpt.com draws, kept as ".gaze.webp", has two more rows where the pet
  // looks in sixteen directions; with Codex's, the whole pet tilts a little.
  property bool looking: false
  property point lookAt: Qt.point(0, 0)
  readonly property bool gazes: source.endsWith(".gaze.webp")
  // The pets fill their frames unevenly: the owl is near twice the fireball.
  // What each one covers at rest, width by height, in frame pixels; a pet
  // larger than the fireball is drawn smaller, to look about its size.
  readonly property var figures: ({bsod: [116, 180], codex: [145, 170], dewey: [182, 180], fireball: [112, 175],
    hoots: [176, 188], "null-signal": [93, 180], rocky: [153, 154], seedy: [115, 180], stacky: [118, 180]})
  readonly property string petId: (/\/pet-([a-z0-9-]+?)(\.gaze)?\.webp$/.exec(source) || ["", ""])[1]
  readonly property real fit: {
    var figure = figures[petId]
    return figure ? Math.min(1, Math.sqrt(112 * 175 / (figure[0] * figure[1]))) : 1
  }
  // The direction it looks in, 0 up and on clockwise by sixteenths, as
  // chatgpt.com has it; -1 while it does something else.
  readonly property int gazeFrame: {
    if (!gazes || !looking || act !== "" || mood !== "idle") return -1
    var dx = lookAt.x - width / 2, dy = lookAt.y - height / 2
    if (Math.sqrt(dx * dx + dy * dy) <= 1) return -1
    return Math.round(((Math.atan2(dx, -dy) * 180 / Math.PI + 360) % 360) / 22.5) % 16
  }
  // Within lookRange of its centre it leans, the more the further aside the
  // point is; beyond, less and less, until twice as far.
  readonly property real lookRange: width * 4
  readonly property real lookFade: {
    if (!looking || gazes) return 0
    var dx = lookAt.x - width / 2, dy = lookAt.y - height / 2
    var distance = Math.sqrt(dx * dx + dy * dy)
    return Math.max(0, Math.min(1, 2 - distance / lookRange))
  }
  property real leanX: lookFade * Math.max(-1, Math.min(1, (lookAt.x - width / 2) / (width * 2)))
  property real leanY: lookFade * Math.max(-1, Math.min(1, (lookAt.y - height / 2) / (height * 2)))
  Behavior on leanX { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
  Behavior on leanY { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

  readonly property int frameWidth: 192
  readonly property int frameHeight: 208
  // Where each animation is on the sheet, and how long a frame of it lasts.
  readonly property var animations: ({
    idle: {row: 0, frames: 6, ms: 280},
    waving: {row: 3, frames: 4, ms: 170},
    jumping: {row: 4, frames: 5, ms: 150},
    failed: {row: 5, frames: 8, ms: 160},
    listening: {row: 6, frames: 6, ms: 220},
    working: {row: 7, frames: 6, ms: 220},
    cheering: {row: 8, frames: 6, ms: 160}
  })
  readonly property var current: animations[act] || animations[mood] || animations.idle
  // AnimatedSprite tells nothing of its loading: a small Image of the same
  // file says whether the sheet is there.
  readonly property bool ready: probe.status === Image.Ready

  // Where it is drawn at rest, from its head to its feet, shrunk as it is.
  readonly property bool measured: opaque.measured
  readonly property real figureTop: height * (1 - fit * (1 - opaque.bounds.y))
  readonly property real figureBottom: height * (1 - fit * (1 - opaque.bounds.y - opaque.bounds.height))

  implicitHeight: Math.round(width * frameHeight / frameWidth)
  onCurrentChanged: sprite.currentFrame = 0
  // Still, it stands as it does at rest.
  onPlayingChanged: if (!playing) sprite.currentFrame = 0

  // Does `name` twice over, then goes back to its mood.
  function perform(name) {
    if (!animations[name]) return
    act = name
    resting.interval = animations[name].frames * animations[name].ms * 2
    resting.restart()
  }

  Timer { id: resting; onTriggered: root.act = "" }

  Opaque {
    id: opaque
    source: sprite.source
    area: Qt.rect(0, 0, root.frameWidth, root.frameHeight)
  }

  Image {
    id: probe
    visible: false
    asynchronous: true
    source: sprite.source
    sourceSize: Qt.size(8, 8)
  }

  // Looking, it holds the frame of that direction.
  Item {
    anchors.fill: parent
    visible: root.gazeFrame >= 0
    clip: true
    // Shrunk on its feet, at the bottom of the frame.
    scale: root.fit
    transformOrigin: Item.Bottom
    Image {
      readonly property real cell: parent.width / root.frameWidth
      source: root.gazes ? sprite.source : ""
      width: 8 * root.frameWidth * cell
      height: 11 * root.frameHeight * cell
      x: -(root.gazeFrame % 8) * parent.width
      y: -(9 + Math.floor(Math.max(0, root.gazeFrame) / 8)) * parent.height
      smooth: true
      mipmap: true
      asynchronous: true
    }
  }

  AnimatedSprite {
    id: sprite
    visible: root.gazeFrame < 0
    anchors.fill: parent
    scale: root.fit
    transformOrigin: Item.Bottom
    source: root.source !== "" ? "file://" + root.source : ""
    frameWidth: root.frameWidth
    frameHeight: root.frameHeight
    frameX: 0
    frameY: root.current.row * root.frameHeight
    frameCount: root.current.frames
    frameDuration: root.current.ms
    interpolate: false
    smooth: true
    loops: AnimatedSprite.Infinite
    running: root.playing && root.visible && Style.duration(100) > 0
    // It turns on its feet, low in the frame, and shifts a few pixels.
    transform: [
      Rotation { origin.x: sprite.width / 2; origin.y: sprite.height * 0.9; angle: root.leanX * 7 },
      Translate { x: root.leanX * sprite.width * 0.04; y: root.leanY * sprite.height * 0.03 }
    ]
  }
}
