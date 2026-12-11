pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import QtQuick.Shapes
import "Markup.js" as Markup
import "Model.js" as Model

// The conversation as a scrolling list that draws only the messages in view.
// It opens on its newest message and stays there as messages arrive; scrolled
// up, it stays where it was put and asks for older messages near the top.
ListView {
  id: root

  property var messages: []
  // Keep the scroll anchor while closed. Catch up once on opening, but
  // always discard the old rows immediately when the account goes away.
  property bool active: true
  property bool dirty: false
  property var service: null
  // The widget's strings, in the language it is set up with.
  property var strings: null
  // The bubble whose text is selected: the message box keeps the keyboard,
  // and copies it from there.
  property TextEdit selecting: null
  function copySelection() {
    if (!selecting || selecting.selectedText === "") return false
    selecting.copy()
    return true
  }
  property real maxHeight: Style.space(440)
  // Room left at the top for the panel's header, which the messages scroll
  // under.
  property real topInset: 0
  // Room under the last message, above the message box; scrolled, the
  // messages run down to the box.
  property real bottomInset: 0
  // The Dot is preparing an answer to a message sent from here: three dots
  // say so under the last message until it replies.
  readonly property bool thinking: service !== null && service.awaitingReply && !service.paused
    && messages.length > 0 && !messages[messages.length - 1].dot
  // Follows the newest message until the list is scrolled away from it.
  property bool atEnd: true
  // True while the rows are brought up to date, and the view settles after.
  property bool settling: false
  // What came with each message, by message: a row holds only its mark.
  property var files: ({})
  // Opened by a reply, the list is only as tall as the Dot's last messages,
  // those after the user's last one, within maxHeight.
  property bool replyOnly: false
  // Their height: -1 for the whole conversation, Infinity while they are not
  // all drawn.
  property real replyHeight: -1
  function measureReply() {
    var last = rows.count - 1
    if (!replyOnly || last < 0 || !rows.get(last).dot) { replyHeight = -1; return }
    var first = last
    while (first > 0 && rows.get(first - 1).dot) first--
    var top = itemAtIndex(first), bottom = itemAtIndex(last)
    replyHeight = top && bottom ? bottom.y + bottom.height - top.y - top.topPadding : Infinity
  }
  onReplyOnlyChanged: measureReply()
  // Messages read like the web app's, in the desktop's font, not the bar's.
  readonly property string textFamily: Qt.application.font.family
  readonly property color dotFill: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.09)
  // Reactions sit in a round badge on the top corner of a message, as on
  // chatgpt.com.
  readonly property real badgeSize: Style.space(24)
  // A light theme takes ChatGPT's light pictures.
  readonly property bool lightTheme: {
    var c = Commons.Color.popups.background
    return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b > 0.5
  }
  // ChatGPT's pictures of the reactions, read as files like the messages' images.
  readonly property string glyphs: "file://" + decodeURIComponent(Qt.resolvedUrl("reactions/").toString().replace(/^[a-z]+:\/\//, ""))

  function date(at) { return new Date(String(at).replace(/(\.\d{3})\d+/, "$1")) }

  // Milliseconds between two messages, or 0 when a time is missing.
  function gap(before, after) {
    var ms = date(after).getTime() - date(before).getTime()
    return isNaN(ms) ? 0 : ms
  }

  // When a message was sent, as "Today at 9:33", "Yesterday at 13:20" or
  // "Dec 7 at 9:19", the year added when it is not this one. The dates and
  // times are written the system's way (LC_TIME), the words in the panel's
  // language.
  SystemClock { id: clock; precision: SystemClock.Hours; enabled: root.visible }

  function stamp(at) {
    var date = root.date(at)
    if (isNaN(date.getTime())) return ""
    var locale = Qt.locale()
    var time = date.toLocaleTimeString(locale, Locale.ShortFormat)
    var today = clock.date
    var yesterday = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 1)
    var t = function(key) { return root.strings ? root.strings.t(key) : "" }
    if (date.toDateString() === today.toDateString()) return t("stampToday").arg(time)
    if (date.toDateString() === yesterday.toDateString()) return t("stampYesterday").arg(time)
    // The day before the month where the system's dates put it so.
    var long = locale.dateFormat(Locale.LongFormat).replace(/d{3,}[,\s]*/, "")
    var dayFirst = long.search(/d/) < long.search(/M/)
    var format = dayFirst ? "d MMM" : "MMM d"
    if (date.getFullYear() !== today.getFullYear()) format += dayFirst ? " yyyy" : ", yyyy"
    return t("stampDay").arg(date.toLocaleDateString(locale, format)).arg(time)
  }

  function duration(seconds) {
    var rest = seconds % 60
    return Math.floor(seconds / 60) + ":" + (rest < 10 ? "0" : "") + rest
  }

  // Each message's text as drawn, by message, kept while its text stays the
  // same: a change to the conversation renders only what is new.
  property var rendered: ({})
  property var rendering: ({})
  function html(message) {
    var known = rendered[message.id]
    var drawn = known && known.text === message.text ? known : {text: message.text, html: Markup.render(message.text, true)}
    rendering[message.id] = drawn
    return drawn.html
  }

  // A row as the list draws it. `lead` is the room above it: 0 for the first
  // message, 1 under a time, 2 after a message from the same side, 3 after
  // one from the other.
  function row(message, previous) {
    var timed = !previous || gap(previous.at, message.at) >= 900000
    return {mid: message.id, dot: message.dot, html: html(message),
      stampAt: timed ? message.at : "", sig: message.sig || "", reacts: message.rsig || "",
      lead: !previous ? 0 : timed ? 1 : previous.dot === message.dot ? 2 : 3}
  }

  // Brings the rows up to date with `messages` by adding, changing and
  // removing rows, so the list keeps the ones it has drawn.
  function sync() {
    var i, index = Object.create(null), attached = Object.create(null), held = null
    settling = true
    // Scrolled up, the list stays on the message at its top, whatever is
    // added above it.
    // It is the first one under the header: at the very top of the list,
    // only the header's margin is under the list's top.
    if (!atEnd && rows.count > 0) {
      var top = indexAt(width / 2, contentY + topMargin + 1)
      var item = top >= 0 ? itemAtIndex(top) : null
      if (item) held = {mid: rows.get(top).mid, offset: item.y - contentY}
    }
    for (i = 0; i < messages.length; i++) {
      index[messages[i].id] = false
      if (messages[i].files && messages[i].files.length) attached[messages[i].id] = messages[i].files
    }
    files = attached
    // A page prepended to the list consists mostly of new IDs. Mark the
    // survivors here so each new row can skip the search for a move.
    for (i = rows.count - 1; i >= 0; i--) {
      const mid = rows.get(i).mid
      if (mid in index) index[mid] = true
      else rows.remove(i)
    }
    rendering = Object.create(null)
    for (i = 0; i < messages.length; i++) {
      var next = row(messages[i], i > 0 ? messages[i - 1] : null)
      if (i >= rows.count || rows.get(i).mid !== next.mid) {
        if (!index[next.mid]) { rows.insert(i, next); continue }
        var existing = i + 1
        while (existing < rows.count && rows.get(existing).mid !== next.mid) existing++
        if (existing >= rows.count) { rows.insert(i, next); continue }
        rows.move(existing, i, 1)
      }
      var known = rows.get(i)
      if (known.html !== next.html || known.stampAt !== next.stampAt || known.lead !== next.lead
          || known.sig !== next.sig || known.reacts !== next.reacts || known.dot !== next.dot) rows.set(i, next)
    }
    // Only the messages still shown keep their rendering.
    rendered = rendering
    if (held) {
      for (i = 0; i < rows.count && rows.get(i).mid !== held.mid; i++) ;
      if (i < rows.count) {
        // Drawn, it goes back exactly where it was.
        positionViewAtIndex(i, ListView.Beginning)
        var kept = itemAtIndex(i)
        if (kept) contentY = kept.y - held.offset
      }
    }
    Qt.callLater(settle)
  }

  function settle() {
    if (atEnd) {
      positionViewAtEnd()
      // positionViewAtEnd leaves out the room under the last message.
      if (contentHeight + topMargin + bottomMargin > height) contentY = originY + contentHeight + bottomMargin - height
    }
    settling = false
    measureReply()
  }

  function nearEnd() { return contentY - originY >= contentHeight - height - 2 }

  // What a hand on the list did: it follows the newest message again once
  // back on it, and older messages are read near the top.
  function moved() {
    if (settling) return
    atEnd = nearEnd()
    if (!atEnd && contentY - originY < Style.space(80) && contentHeight > height && service) service.loadOlder()
  }

  onMessagesChanged: {
    dirty = !active && messages.length > 0
    if (!dirty) sync()
  }
  onActiveChanged: if (active && dirty) { dirty = false; sync() }
  onThinkingChanged: if (atEnd) Qt.callLater(settle)
  onMovementEnded: moved()
  onContentYChanged: if (moving) moved()
  onContentHeightChanged: if (atEnd) Qt.callLater(settle)
  onHeightChanged: if (atEnd) Qt.callLater(settle)

  height: Math.min((replyHeight >= 0 ? replyHeight : contentHeight) + topInset + bottomInset, maxHeight)
  topMargin: topInset
  bottomMargin: bottomInset
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  // Rows a little out of view are kept drawn, for the scrolling to be smooth.
  cacheBuffer: Style.space(800)

  // Three dots that light up in turn, in a grey pill on the Dot's side.
  footer: Item {
    width: ListView.view.width
    height: root.thinking ? thought.height + Style.space(10) : 0
    visible: root.thinking

    Rectangle {
      id: thought
      y: Style.space(10)
      width: dots.width + Style.space(14) * 2
      height: Style.space(34)
      radius: height / 2
      color: root.dotFill

      Row {
        id: dots
        anchors.centerIn: parent
        spacing: Style.space(5)
        Repeater {
          model: 3
          Rectangle {
            id: dot
            required property int index
            width: Style.space(7)
            height: width
            radius: width / 2
            color: Commons.Color.popups.text
            opacity: 0.3
            // Each dot lights up after the one before it.
            SequentialAnimation on opacity {
              running: root.thinking && Style.duration(100) > 0
              loops: Animation.Infinite
              PauseAnimation { duration: dot.index * 200 }
              NumberAnimation { to: 0.85; duration: 300; easing.type: Easing.OutQuad }
              NumberAnimation { to: 0.3; duration: 300; easing.type: Easing.InQuad }
              PauseAnimation { duration: (2 - dot.index) * 200 + 300 }
            }
          }
        }
      }
    }
  }
  model: ListModel { id: rows }

  // The wheel moves the list before this hears of it. Omarchy's WheelScroll
  // stops short of the margins, which would hide the last message under the
  // message box; this one runs from the top margin to the bottom one.
  WheelHandler {
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    target: null
    onWheel: function(event) {
      var delta = event.pixelDelta.y * Style.touchpadScrollFactor
        || event.angleDelta.y / 120 * Style.spacing.popupRowHeight * 3
      if (delta === 0) { event.accepted = false; return }
      var top = root.originY - root.topMargin
      var bottom = Math.max(top, root.originY + root.contentHeight + root.bottomMargin - root.height)
      var next = Math.max(top, Math.min(bottom, root.contentY - delta))
      if (next !== root.contentY) root.contentY = next
      event.accepted = true
      Qt.callLater(root.moved)
    }
  }

  // Older messages are on their way: a spinner as chatgpt.com draws one,
  // below the time over the first message, so as not to hide it.
  Rectangle {
    id: spinner
    readonly property bool loading: root.service !== null && root.service.loadingOlder
    anchors.horizontalCenter: parent.horizontalCenter
    y: root.topInset + Style.space(30)
    z: 2
    width: Style.space(28)
    height: width
    radius: width / 2
    color: Commons.Color.popups.background
    visible: opacity > 0
    opacity: loading ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(150) } }
    Accessible.role: Accessible.Animation
    Accessible.name: root.strings ? root.strings.t("loadingOlder") : ""

    Shape {
      anchors.centerIn: parent
      width: Style.space(18)
      height: width
      preferredRendererType: Shape.CurveRenderer
      RotationAnimator on rotation {
        running: spinner.visible
        from: 0; to: 360
        duration: 800
        loops: Animation.Infinite
      }
      // A faint ring, and a quarter of it darker, turning.
      ShapePath {
        strokeColor: Util.alpha(Commons.Color.muted, 0.25)
        strokeWidth: Style.space(2)
        fillColor: "transparent"
        PathAngleArc { centerX: Style.space(9); centerY: Style.space(9); radiusX: Style.space(8); radiusY: Style.space(8); startAngle: 0; sweepAngle: 360 }
      }
      ShapePath {
        strokeColor: Commons.Color.muted
        strokeWidth: Style.space(2)
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        PathAngleArc { centerX: Style.space(9); centerY: Style.space(9); radiusX: Style.space(8); radiusY: Style.space(8); startAngle: -90; sweepAngle: 90 }
      }
    }
  }

  // The conversation as chatgpt.com draws it: the user's messages in the
  // accent color on the right, the Dot's in grey on the left, and the time
  // centered above the first message after a pause.
  delegate: MessageRow {}

  component MessageRow: Column {
    id: entry
    required property string mid
    required property bool dot
    required property string html
    required property string stampAt
    required property string sig
    required property string reacts
    required property int lead
    // Its reactions, the Dot's then the user's: "+" marks the user's.
    readonly property var reactions: reacts === "" ? [] : reacts.split(" ").map(function(r) {
      return {emoji: r.replace(/^\+/, ""), mine: r.charAt(0) === "+"}
    })
    readonly property string mine: {
      var own = reactions.filter(function(r) { return r.mine })
      return own.length ? own[0].emoji : ""
    }
    // A message still on its way has no ID to react to.
    readonly property bool reactable: Model.ID.test(mid) && root.service !== null
    // The six reactions are offered above the message.
    property bool picking: false
    readonly property bool pointed: entryHover.hovered || pickerHovered
    property bool pickerHovered: false
    onPointedChanged: if (pointed) closing.stop(); else closing.restart()
    Timer { id: closing; interval: 400; onTriggered: entry.picking = false }
    function react(emoji) {
      picking = false
      if (root.service) root.service.react(mid, emoji === mine ? "" : emoji)
    }
    z: picking ? 10 : 0
    HoverHandler { id: entryHover }
    // Reading `sig` has this looked up again when what came with it changes.
    readonly property var attached: sig !== "" && root.files[mid] ? root.files[mid] : []
    readonly property real room: Math.floor(width * 0.86)
    readonly property color fill: dot ? root.dotFill : Commons.Color.accent
    readonly property color ink: dot ? Commons.Color.popups.text : Commons.Color.popups.background
    width: ListView.view.width
    // A row drawn, or grown, changes what the reply measures.
    onHeightChanged: if (root.replyOnly) Qt.callLater(root.measureReply)
    Component.onCompleted: if (root.replyOnly) Qt.callLater(root.measureReply)
    topPadding: (lead === 0 ? 0 : lead === 1 ? Style.space(14) : lead === 2 ? Style.space(5) : Style.space(10))
      + (reactions.length ? Math.round(root.badgeSize * 0.6) : 0)
    spacing: Style.space(6)

    Text {
      visible: text !== ""
      anchors.horizontalCenter: parent.horizontalCenter
      bottomPadding: Style.space(2)
      textFormat: Text.PlainText
      text: entry.stampAt ? root.stamp(entry.stampAt) : ""
      color: Commons.Color.muted
      font.family: root.textFamily
      font.pixelSize: Style.font.caption
    }

    Repeater {
      model: entry.attached

      Item {
        id: piece
        required property var modelData
        required property int index
        readonly property bool isFile: modelData.kind === "file"
        readonly property bool waiting: modelData.kind === "image" && root.service !== null
          && root.service.media.pending(modelData.id)
        readonly property bool inView: waiting && root.active && entry.y + y + height > root.contentY + root.topInset
          && entry.y + y < root.contentY + root.height - root.bottomInset
        onInViewChanged: if (waiting) root.service.media.showing(piece, inView)
        Component.onDestruction: if (inView && root.service) root.service.media.showing(piece, false)
        readonly property bool pictured: modelData.kind === "image" && picture.status !== Image.Error
          && !(waiting && root.service.media.failed(modelData.id))
        // An image the Dot wrote in its text, rather than a file sent.
        readonly property bool written: /~md\d+$/.test(String(modelData.id))
        // Its own size, from ChatGPT or once read; nothing yet before.
        readonly property real naturalWidth: modelData.w > 0 ? modelData.w : picture.implicitWidth
        readonly property real naturalHeight: modelData.w > 0 && modelData.h > 0 ? modelData.h : picture.implicitHeight
        // As chatgpt.com shows it: its own size, never larger, at most 200
        // high and as wide as the message allows (200 for one in the text).
        readonly property real fit: naturalWidth > 0 && naturalHeight > 0
          ? Math.min(1, Math.min(entry.room, Style.space(written ? 200 : 480)) / Style.space(naturalWidth),
            Style.space(200) / Style.space(naturalHeight)) : 0
        readonly property real pictureWidth: fit > 0 ? Math.round(Style.space(naturalWidth) * fit) : Style.space(120)
        readonly property real pictureHeight: fit > 0 ? Math.round(Style.space(naturalHeight) * fit) : Style.space(120)
        anchors.right: entry.dot ? undefined : parent.right
        width: pictured ? pictureWidth : isFile ? fileCard.width : chip.width
        height: pictured ? pictureHeight : isFile ? fileCard.height : chip.height

        ClippingRectangle {
          anchors.fill: parent
          visible: piece.pictured
          radius: Style.space(piece.written ? 6 : 8)
          color: root.dotFill
          border.width: 1
          border.color: Util.alpha(Commons.Color.popups.text, 0.12)
          Image {
            id: picture
            anchors.fill: parent
            // A message on its way shows its images from wherever they were
            // added, whatever their names hold.
            source: piece.modelData.kind === "image" && !piece.waiting
              ? "file://" + String(piece.modelData.path).split("/").map(encodeURIComponent).join("/") : ""
            // Large ones are read smaller; their size is still known well
            // enough to fit them, as they show at most 200 high.
            sourceSize.height: Style.space(400)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
          }
        }

        Rectangle {
          id: fileCard
          visible: piece.isFile
          width: Math.min(entry.room, Style.space(236))
          height: Style.space(52)
          radius: Style.space(12)
          color: pieceArea.containsMouse ? Util.mix(root.dotFill, Commons.Color.popups.text, 0.07) : root.dotFill
          border.width: 1
          border.color: Util.alpha(Commons.Color.popups.text, pieceArea.containsMouse ? 0.26 : 0.12)
          Accessible.role: pieceArea.opens ? Accessible.Button : Accessible.StaticText
          Accessible.name: fileName.text
          Accessible.description: fileType.text
          Accessible.onPressAction: if (pieceArea.opens) pieceArea.openAttachment()

          Row {
            id: fileContent
            anchors.fill: parent
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            spacing: Style.space(9)

            Rectangle {
              id: fileIcon
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(30)
              height: width
              radius: Style.space(7)
              color: Util.mix(root.dotFill, Commons.Color.accent, 0.22)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F0214}"
                font.family: Style.font.family
                font.pixelSize: Style.space(17)
                color: Commons.Color.popups.text
              }
            }

            Column {
              anchors.verticalCenter: parent.verticalCenter
              width: fileContent.width - fileIcon.width - fileContent.spacing

              Text {
                id: fileName
                width: parent.width
                elide: Text.ElideMiddle
                textFormat: Text.PlainText
                text: piece.modelData.name || (root.strings ? root.strings.t("file") : "")
                color: Commons.Color.popups.text
                font.family: root.textFamily
                font.pixelSize: Style.font.body
                font.weight: Font.DemiBold
              }

              Text {
                id: fileType
                textFormat: Text.PlainText
                text: {
                  var suffix = /^.+\.([a-z0-9]{1,8})$/i.exec(piece.modelData.name)
                  return suffix ? suffix[1].toUpperCase() : (root.strings ? root.strings.t("file") : "")
                }
                color: Util.mix(root.dotFill, Commons.Color.popups.text, 0.66)
                font.family: root.textFamily
                font.pixelSize: Style.font.caption
              }
            }
          }
        }

        // A link, a call, or an image that could not be shown: named.
        Rectangle {
          id: chip
          visible: !piece.pictured && !piece.isFile
          width: Math.min(chipLabel.implicitWidth, entry.room) + Style.space(12) * 2
          height: chipLabel.implicitHeight + Style.space(7) * 2
          radius: height / 2
          color: entry.fill
          Text {
            id: chipLabel
            x: Style.space(12)
            y: Style.space(7)
            width: Math.min(implicitWidth, entry.room)
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
            text: piece.modelData.kind === "call"
              ? "\u{F03F2}  " + (root.strings ? root.strings.t("call").arg(root.duration(piece.modelData.seconds)) : "")
              : (piece.modelData.kind === "link" ? "\u{F0337}  " : "\u{F0214}  ") + piece.modelData.name
            color: entry.ink
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.underline: piece.modelData.kind === "link" && pieceArea.containsMouse
          }
        }

        MouseArea {
          id: pieceArea
          readonly property bool opens: (piece.pictured && !piece.waiting) || piece.modelData.kind === "link"
            || (piece.isFile && !!piece.modelData.file)
          anchors.fill: parent
          enabled: opens
          hoverEnabled: opens
          cursorShape: opens ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: openAttachment()
          function openAttachment() {
            if (!root.service) return
            if (piece.modelData.kind === "link") root.service.openLink(piece.modelData.url)
            else if (piece.isFile) root.service.openSent(piece.modelData.file)
            else root.service.openFile(piece.modelData.path)
          }
        }

        // A message without text takes its reactions on what came with it.
        Reactions { message: entry; active: piece.index === 0 && entry.html === "" }
      }
    }

    Rectangle {
      id: bubble
      readonly property real sidePadding: Style.space(12)
      visible: entry.html !== ""
      anchors.right: entry.dot ? undefined : parent.right
      width: body.width + sidePadding * 2
      height: body.height + Style.space(8) * 2
      radius: Math.min(height / 2, Style.space(17))
      color: entry.fill

      // Its text can be selected, as on chatgpt.com, without taking the
      // keyboard from the message box.
      TextEdit {
        id: body
        x: bubble.sidePadding
        y: Style.space(8)
        // Its width on one line fits the bubble to a short message.
        width: Math.min(Math.ceil(implicitWidth), entry.room - bubble.sidePadding * 2)
        wrapMode: TextEdit.Wrap
        readOnly: true
        selectByMouse: true
        activeFocusOnPress: false
        selectionColor: entry.ink
        selectedTextColor: entry.fill
        // One selection at a time in the conversation.
        onSelectedTextChanged: {
          if (selectedText !== "") {
            if (root.selecting && root.selecting !== body) root.selecting.deselect()
            root.selecting = body
          } else if (root.selecting === body) {
            root.selecting = null
          }
        }
        // Markup.render escapes the Dot’s text and writes every tag itself.
        textFormat: TextEdit.RichText
        // A RichText leaves out linkColor: links take the ink here. Bold is
        // semibold, lighter beside the regular text.
        text: entry.html.replace(/<a href=/g, '<a style="color:' + entry.ink + '" href=')
          .replace(/<b>/g, '<span style="font-weight:600">').replace(/<\/b>/g, "</span>")
        color: entry.ink
        font.family: root.textFamily
        font.pixelSize: Style.font.subtitle
        onLinkActivated: function(link) { if (root.service) root.service.openLink(link) }
        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.NoButton
          cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor
        }
      }

      Reactions { message: entry; active: entry.html !== "" }
    }
  }

  // A reaction as ChatGPT draws it on a message: white, fading to the right.
  component Glyph: Image {
    property string emoji: ""
    source: Model.GLYPHS[emoji] ? root.glyphs + Model.GLYPHS[emoji] + ".png" : ""
    sourceSize.width: 64
    sourceSize.height: 64
    smooth: true
    mipmap: true
  }

  // On a message: its reactions in badges over its top corner, the Dot's
  // grey, the user's in the accent color. Pointed at, the message has
  // ChatGPT's button beside it, centred on it, that opens the six under the
  // pointer; a click on a badge opens them too.
  component Reactions: Item {
    id: reactions
    required property MessageRow message
    property bool active: true
    readonly property bool dotSide: message.dot
    // What the six open from, the button or a badge, in this item's
    // coordinates.
    property rect from: Qt.rect(0, 0, 0, 0)
    function openFrom(x, y, w, h) {
      from = Qt.rect(x, y, w, h)
      message.picking = true
    }
    anchors.fill: parent
    z: 5
    visible: active

    Row {
      id: badges
      x: reactions.dotSide ? reactions.width - width + root.badgeSize / 2 - Style.space(4)
        : -root.badgeSize / 2 + Style.space(4)
      y: -root.badgeSize + Style.space(7)
      spacing: -Style.space(7)
      layoutDirection: reactions.dotSide ? Qt.LeftToRight : Qt.RightToLeft
      Repeater {
        model: reactions.message.reactions
        Rectangle {
          id: badge
          required property var modelData
          width: root.badgeSize
          height: width
          radius: width / 2
          // ChatGPT's pictures here are white in both themes: in a light
          // one, the Dot's badge is dark enough to hold them.
          color: modelData.mine ? Commons.Color.accent
            : root.lightTheme ? Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.45) : root.dotFill
          border.width: Style.space(2)
          border.color: Commons.Color.popups.background
          Glyph {
            anchors.centerIn: parent
            width: Math.round(parent.width * 0.5)
            height: width
            emoji: badge.modelData.emoji
          }
          MouseArea {
            anchors.fill: parent
            enabled: reactions.message.reactable
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            // A badge opens the six again, from where it is.
            onClicked: reactions.openFrom(badges.x + badge.x, badges.y + badge.y, badge.width, badge.height)
          }
        }
      }
    }

    // ChatGPT's button: a face with a plus, beside the message.
    Rectangle {
      id: offer
      readonly property bool shown: reactions.message.reactable && (reactions.message.pointed || reactions.message.picking)
      x: reactions.dotSide ? reactions.width + Style.space(9) : -width - Style.space(9)
      y: (reactions.height - height) / 2
      width: Style.space(28)
      height: width
      radius: width / 2
      color: offerArea.containsMouse || reactions.message.picking ? root.dotFill : "transparent"
      opacity: shown ? 1 : 0
      visible: opacity > 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }
      Shape {
        anchors.centerIn: parent
        width: 16
        height: 16
        scale: Style.space(16) / 16
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          fillColor: offerArea.containsMouse || reactions.message.picking ? Commons.Color.popups.text : Commons.Color.muted
          strokeWidth: -1
          PathSvg { path: "M8 1.475c.288 0 .525.238.525.525A.53.53 0 0 1 8 2.525 5.473 5.473 0 0 0 2.525 8 5.473 5.473 0 0 0 8 13.475 5.473 5.473 0 0 0 13.475 8c0-.287.238-.525.525-.525s.525.238.525.525A6.53 6.53 0 0 1 8 14.525 6.53 6.53 0 0 1 1.475 8 6.53 6.53 0 0 1 8 1.475M9.85 9.313a.53.53 0 0 1 .725-.188c.25.15.338.463.188.713A3.19 3.19 0 0 1 8 11.438a3.19 3.19 0 0 1-2.763-1.6.516.516 0 0 1 .188-.713.53.53 0 0 1 .725.188A2.11 2.11 0 0 0 8 10.387c.787 0 1.487-.425 1.85-1.075M6.3 5.3c.275.05.45.275.525.413a1.36 1.36 0 0 1 0 1.237c-.087.162-.3.425-.662.425s-.575-.263-.663-.425a1.46 1.46 0 0 1 0-1.238c.088-.162.3-.425.663-.425zM9.963 5.3c.287.05.45.275.537.413a1.463 1.463 0 0 1 0 1.237c-.087.162-.3.425-.662.425s-.575-.263-.663-.425a1.355 1.355 0 0 1 0-1.237c.088-.163.3-.425.663-.425zM12.663.813c.3 0 .524.237.524.525v1.475h1.476c.3 0 .524.237.524.524a.52.52 0 0 1-.524.525h-1.476v1.475a.52.52 0 0 1-.524.526.53.53 0 0 1-.526-.525V3.863h-1.475a.53.53 0 0 1-.525-.525c0-.288.238-.525.525-.525h1.475V1.338c0-.288.238-.525.525-.525" }
        }
      }
      MouseArea {
        id: offerArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          if (reactions.message.picking) reactions.message.picking = false
          else reactions.openFrom(offer.x, offer.y, offer.width, offer.height)
        }
      }
    }

    // The six in a pill, as ChatGPT opens them: under the button, or over it
    // when they would be cut off below; reaching toward the message, 8 px
    // past the button's edge on the far side, or the other way when there is
    // no room.
    Rectangle {
      id: picker
      readonly property bool open: reactions.active && reactions.message.picking
      // Read again on opening and on scrolling: where the button is in the
      // list, against the bottom of what shows above the message box.
      readonly property real gap: Style.space(10)
      readonly property real reach: Style.space(8)
      // Where the message sits in the list, read again on opening and while
      // the list scrolls.
      readonly property point at: {
        if (!open) return Qt.point(0, 0)
        root.contentY
        return reactions.mapToItem(root, 0, 0)
      }
      readonly property bool over: at.y + reactions.from.y + reactions.from.height + gap + height > root.height - root.bottomInset
      // The pill's left edge in the message's coordinates.
      readonly property real towardMessage: reactions.dotSide ? reactions.from.x + reactions.from.width + reach - width : reactions.from.x - reach
      readonly property real awayFromMessage: reactions.dotSide ? reactions.from.x - reach : reactions.from.x + reactions.from.width + reach - width
      readonly property bool fits: at.x + towardMessage >= 0 && at.x + towardMessage + width <= root.width
      visible: open
      x: Math.max(-at.x, Math.min(fits ? towardMessage : awayFromMessage, root.width - at.x - width))
      y: over ? reactions.from.y - height - gap : reactions.from.y + reactions.from.height + gap
      width: choices.width + Style.space(6) * 2
      height: Style.space(48)
      radius: height / 2
      color: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.14)
      border.width: 1
      border.color: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.22)
      HoverHandler { onHoveredChanged: reactions.message.pickerHovered = hovered }
      Row {
        id: choices
        anchors.centerIn: parent
        Repeater {
          model: picker.open ? Model.REACTIONS : []
          Rectangle {
            id: choice
            required property string modelData
            readonly property bool chosen: modelData === reactions.message.mine
            width: Style.space(36)
            height: width
            radius: width / 2
            color: chosen || choiceArea.containsMouse ? Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.24) : "transparent"
            // ChatGPT's colored picture of each.
            Image {
              anchors.centerIn: parent
              width: Style.space(22)
              height: width
              source: root.glyphs + (root.lightTheme ? "color-light/" : "color/") + Model.GLYPHS[choice.modelData] + ".png"
              sourceSize.width: 96
              sourceSize.height: 96
              smooth: true
              mipmap: true
            }
            MouseArea {
              id: choiceArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: reactions.message.react(choice.modelData)
            }
          }
        }
      }
    }
  }
}
