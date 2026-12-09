import QtQuick
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Markup.js" as Markup

// The conversation as a scrolling list that draws only the messages in view.
// It opens on its newest message and stays there as messages arrive; scrolled
// up, it stays where it was put and asks for older messages near the top.
ListView {
  id: root

  property var messages: []
  property var service: null
  // The widget's strings, in the language it is set up with.
  property var strings: null
  property real maxHeight: Style.space(440)
  // The Dot is working on an answer: a bubble says so under the last message.
  property bool thinking: false
  // Follows the newest message until the list is scrolled away from it.
  property bool atEnd: true
  // True while the rows are brought up to date, and the view settles after.
  property bool settling: false
  // What came with each message, by message: a row holds only its mark.
  property var files: ({})
  // Messages read like the web app's, in the desktop's font, not the bar's.
  readonly property string textFamily: Qt.application.font.family
  readonly property color dotFill: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.09)

  function date(at) { return new Date(String(at).replace(/(\.\d{3})\d+/, "$1")) }

  // Milliseconds between two messages, or 0 when a time is missing.
  function gap(before, after) {
    var ms = date(after).getTime() - date(before).getTime()
    return isNaN(ms) ? 0 : ms
  }

  function stamp(at) {
    var date = root.date(at)
    if (isNaN(date.getTime())) return ""
    var locale = Qt.locale(strings ? strings.formatLocale : Commons.I18n.formatLocale)
    return date.toDateString() === new Date().toDateString()
      ? date.toLocaleTimeString(locale, Locale.ShortFormat)
      : date.toLocaleString(locale, Locale.ShortFormat)
  }

  function duration(seconds) {
    var rest = seconds % 60
    return Math.floor(seconds / 60) + ":" + (rest < 10 ? "0" : "") + rest
  }

  // A row as the list draws it. `lead` is the room above it: 0 for the first
  // message, 1 under a time, 2 after a message from the same side, 3 after
  // one from the other.
  function row(message, previous) {
    var timed = !previous || gap(previous.at, message.at) >= 900000
    return {mid: message.id, dot: message.dot, html: Markup.render(message.text),
      stamp: timed ? stamp(message.at) : "", sig: message.sig || "",
      lead: !previous ? 0 : timed ? 1 : previous.dot === message.dot ? 2 : 3}
  }

  // Brings the rows up to date with `messages` by adding, changing and
  // removing rows, so the list keeps the ones it has drawn.
  function sync() {
    var i, index = {}, attached = {}, held = null
    settling = true
    // Scrolled up, the list stays on the message at its top, whatever is
    // added above it.
    if (!atEnd && rows.count > 0) {
      var top = indexAt(width / 2, contentY + 1)
      var item = top >= 0 ? itemAtIndex(top) : null
      if (item) held = {mid: rows.get(top).mid, offset: item.y - contentY}
    }
    for (i = 0; i < messages.length; i++) {
      index[messages[i].id] = true
      if (messages[i].files && messages[i].files.length) attached[messages[i].id] = messages[i].files
    }
    files = attached
    for (i = rows.count - 1; i >= 0; i--) if (!index[rows.get(i).mid]) rows.remove(i)
    for (i = 0; i < messages.length; i++) {
      var next = row(messages[i], i > 0 ? messages[i - 1] : null)
      if (i >= rows.count || rows.get(i).mid !== next.mid) { rows.insert(i, next); continue }
      var known = rows.get(i)
      if (known.html !== next.html || known.stamp !== next.stamp || known.lead !== next.lead
          || known.sig !== next.sig || known.dot !== next.dot) rows.set(i, next)
    }
    if (held) {
      for (i = 0; i < rows.count && rows.get(i).mid !== held.mid; i++) ;
      if (i < rows.count) {
        positionViewAtIndex(i, ListView.Beginning)
        contentY -= held.offset
      }
    }
    Qt.callLater(settle)
  }

  function settle() {
    if (atEnd) positionViewAtEnd()
    settling = false
  }

  function nearEnd() { return contentY - originY >= contentHeight - height - 2 }

  // What a hand on the list did: it follows the newest message again once
  // back on it, and older messages are read near the top.
  function moved() {
    if (settling) return
    atEnd = nearEnd()
    if (!atEnd && contentY - originY < Style.space(80) && contentHeight > height && service) service.loadOlder()
  }

  onMessagesChanged: sync()
  onThinkingChanged: if (atEnd) Qt.callLater(settle)
  onMovementEnded: moved()
  onContentYChanged: if (moving) moved()
  onContentHeightChanged: if (atEnd) Qt.callLater(settle)
  onHeightChanged: if (atEnd) Qt.callLater(settle)

  height: Math.min(contentHeight, maxHeight)
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  // Rows a little out of view are kept drawn, for the scrolling to be smooth.
  cacheBuffer: Style.space(800)
  model: ListModel { id: rows }

  // The wheel moves the list before this hears of it.
  WheelScroll { flickable: root; onWheel: Qt.callLater(root.moved) }

  // Older messages are on their way.
  Rectangle {
    anchors.horizontalCenter: parent.horizontalCenter
    y: Style.space(4)
    z: 2
    visible: opacity > 0
    opacity: root.service && root.service.loadingOlder ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(150) } }
    width: loadingLabel.implicitWidth + Style.space(12) * 2
    height: loadingLabel.implicitHeight + Style.space(5) * 2
    radius: height / 2
    color: Commons.Color.popups.background
    border.width: 1
    border.color: root.dotFill
    Text {
      id: loadingLabel
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.strings ? root.strings.t("loadingOlder") : ""
      color: Commons.Color.muted
      font.family: root.textFamily
      font.pixelSize: Style.font.caption
    }
  }

  // The Dot thinking, as chatgpt.com shows it: a thought cloud and three dots
  // that light up in turn, in a grey pill on the Dot's side.
  footer: Item {
    width: ListView.view.width
    height: root.thinking ? thought.height + Style.space(10) : 0
    visible: root.thinking

    Rectangle {
      id: thought
      y: Style.space(10)
      width: thoughtRow.width + Style.space(12) * 2
      height: Style.space(34)
      radius: height / 2
      color: root.dotFill

      Row {
        id: thoughtRow
        x: Style.space(12)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(8)

        ThoughtCloud {
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(18)
          height: width
          color: Commons.Color.popups.text
        }

        Row {
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)
          Repeater {
            model: 3
            Rectangle {
              id: dot
              required property int index
              width: Style.space(6)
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
  }

  // The conversation as chatgpt.com draws it: the user's messages in the
  // accent color on the right, the Dot's in grey on the left, and the time
  // centered above the first message after a pause.
  delegate: Column {
    id: entry
    required property string mid
    required property bool dot
    required property string html
    required property string stamp
    required property string sig
    required property int lead
    // Reading `sig` has this looked up again when what came with it changes.
    readonly property var attached: sig !== "" && root.files[mid] ? root.files[mid] : []
    readonly property real room: Math.floor(width * 0.86)
    readonly property color fill: dot ? root.dotFill : Commons.Color.accent
    readonly property color ink: dot ? Commons.Color.popups.text : Commons.Color.popups.background
    width: ListView.view.width
    topPadding: lead === 0 ? 0 : lead === 1 ? Style.space(14) : lead === 2 ? Style.space(5) : Style.space(10)
    spacing: Style.space(6)

    Text {
      visible: entry.stamp !== ""
      anchors.horizontalCenter: parent.horizontalCenter
      bottomPadding: Style.space(2)
      textFormat: Text.PlainText
      text: entry.stamp
      color: Commons.Color.muted
      font.family: root.textFamily
      font.pixelSize: Style.font.caption
    }

    Repeater {
      model: entry.attached

      Item {
        id: piece
        required property var modelData
        readonly property bool pictured: modelData.kind === "image" && picture.status !== Image.Error
        // An image keeps its shape, within the bubbles' width and a height.
        readonly property real shape: modelData.w > 0 && modelData.h > 0 ? modelData.h / modelData.w
          : picture.implicitWidth > 0 ? picture.implicitHeight / picture.implicitWidth : 1
        readonly property real pictureWidth: Math.min(Style.space(220), entry.room, Style.space(260) / shape)
        anchors.right: entry.dot ? undefined : parent.right
        width: pictured ? pictureWidth : chip.width
        height: pictured ? Math.round(pictureWidth * shape) : chip.height

        ClippingRectangle {
          anchors.fill: parent
          visible: piece.pictured
          radius: Style.space(14)
          color: root.dotFill
          Image {
            id: picture
            anchors.fill: parent
            source: piece.modelData.kind === "image" ? "file://" + piece.modelData.path : ""
            sourceSize.width: Math.ceil(piece.pictureWidth * 2)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
          }
        }

        // A file, a link, a call, or an image that could not be shown: named.
        Rectangle {
          id: chip
          visible: !piece.pictured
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
          readonly property bool opens: piece.pictured || piece.modelData.kind === "link"
          anchors.fill: parent
          enabled: opens
          hoverEnabled: opens
          cursorShape: opens ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: {
            if (!root.service) return
            if (piece.modelData.kind === "link") root.service.openLink(piece.modelData.url)
            else root.service.openFile(piece.modelData.path)
          }
        }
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

      Text {
        id: body
        x: bubble.sidePadding
        y: Style.space(8)
        // Its width on one line fits the bubble to a short message.
        width: Math.min(Math.ceil(implicitWidth), entry.room - bubble.sidePadding * 2)
        wrapMode: Text.Wrap
        // Markup.render escapes the Dot's text and writes every tag itself.
        textFormat: Text.StyledText
        text: entry.html
        color: entry.ink
        linkColor: color
        font.family: root.textFamily
        font.pixelSize: Style.font.subtitle
        onLinkActivated: function(link) { if (root.service) root.service.openLink(link) }
        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.NoButton
          cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor
        }
      }
    }
  }
}
