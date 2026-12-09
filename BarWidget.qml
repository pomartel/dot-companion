import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A click shows the conversation, with a field to write to the Dot and a
// microphone that dictates into it with Omarchy's dictation; nothing goes out
// until the send button or Enter says so. A reply opens the same panel,
// without taking the keyboard.
//
// `omarchy-shell pomartel.dot-companion dictate`, bound to a key, dictates with the panel
// closed: once to start, once more to send what was said. `cancel` drops it.
//
// Settings, in the widget's shell.json entry:
//   "replyNotifications"        how a reply to a message sent from here shows:
//                               "plugin" opens the panel (unless set), "system"
//                               sends a desktop notification, "off" neither
//   "replyTimeout"              how many seconds that panel or notification
//                               stays: 8 unless set, up to 600, 0 to leave it
//   "language"                  the panel's language, as "fr": one of the
//                               catalogs in i18n; Omarchy's unless set
//   "panelWidth", "panelHeight" the panel's size: 360 to 1000 (380 unless
//                               set) and 280 to 1200 (560 unless set); the
//                               height is the most it grows to before the
//                               conversation scrolls
BarWidget {
  id: root

  // Secondary text, readable on light themes too.
  readonly property color faint: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.62)
  moduleName: "pomartel.dot-companion"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor(moduleName) : null
  readonly property var messages: service ? service.messages : []
  readonly property string dotName: service && service.name ? service.name : strings.t("title")
  property bool panelOpen: false
  // The panel shows the widget's settings instead of the conversation.
  property bool settingsOpen: false

  // Changes the widget's shell.json entry: a null value takes the setting out.
  function save(values) {
    var entry = {id: moduleName}
    for (var key in settings) if (key !== "id") entry[key] = settings[key]
    for (key in values) {
      if (values[key] === null) delete entry[key]
      else entry[key] = values[key]
    }
    settings = entry
    if (bar && bar.shell && typeof bar.shell.updateEntryInline === "function") bar.shell.updateEntryInline(moduleName, entry)
  }
  // What the bar asks of a widget with a panel, to open it from a key:
  // `open`, `close` and `opened`.
  readonly property bool opened: panelOpen
  function open() { openPanel() }
  // Opened by a reply: the panel leaves the keyboard with the window in use
  // until it is clicked, and goes away by itself.
  property bool quiet: false
  // "recording" while the microphone listens, "landing" while the dictated
  // text is on its way to the field, "sending" while it goes out.
  property string phase: ""
  readonly property string replyNotifications: {
    var how = String(setting("replyNotifications", "") || "")
    return how === "system" || how === "off" ? how : "plugin"
  }
  readonly property int replyTimeout: {
    var seconds = Number(setting("replyTimeout", 8))
    return isNaN(seconds) ? 8 : Math.max(0, Math.min(600, Math.round(seconds)))
  }
  // "pet" puts the Dot's own avatar on the bar, in its colors, when it is a
  // Codex pet; the cloud otherwise.
  readonly property bool petOnBar: String(setting("barIcon", "") || "") === "pet"
  readonly property string mood: phase === "recording" || phase === "landing" ? "listening"
    : phase === "sending" || delivering || (service && service.awaitingReply) ? "working" : "idle"
  // What the header says under the Dot's name: that it is paused.
  readonly property string presence: service && service.paused ? strings.t("paused") : ""
  readonly property int panelWidth: Math.max(360, Math.min(1000, Math.round(Number(setting("panelWidth", 380))) || 380))
  readonly property int panelHeight: Math.max(280, Math.min(1200, Math.round(Number(setting("panelHeight", 560))) || 560))
  // The dictation was ended with the send button: what was said goes out.
  property bool sendWhenLanded: false
  // A dictation started with the panel closed: what was said lands in a field
  // that is not shown, and goes out at once.
  property bool headless: false
  readonly property bool canDictate: service !== null && service.dictationAvailable
  readonly property var landingField: headless ? catcher : field
  // What was dictated with the panel closed is on its way out.
  property bool sendingUnseen: false
  // The bar icon shows a dictation the closed panel cannot: lit while it
  // records, fading in and out until the message is sent.
  readonly property bool listening: headless && phase === "recording"
  readonly property bool delivering: (headless && phase === "landing") || sendingUnseen
  // Escape during a dictation: what was said is dropped when it lands.
  property bool dropped: false
  property string problem: ""
  readonly property bool signedOut: service !== null && service.signedOut

  onServiceChanged: if (service) service.registerWidget(root)
  onPanelOpenChanged: {
    if (panelOpen) pet.perform("waving")
    else settingsOpen = false
  }
  onProblemChanged: if (problem !== "") pet.perform("failed")
  Connections {
    target: root.service
    function onReplied() { pet.perform("cheering"); barPet.perform("cheering") }
  }
  Component.onCompleted: if (service) service.registerWidget(root)
  Component.onDestruction: {
    if (phase === "recording" && service) service.dictation("stop", null)
    if (service) service.unregisterWidget(root)
  }

  function close() {
    // Text still on its way would be typed into the window underneath.
    if (phase === "landing") { dropped = true; return }
    if (phase === "recording") {
      dropped = true
      finishDictation()
      return
    }
    panelOpen = false
    quiet = false
  }

  // A click in a panel a reply opened makes it an ordinary one.
  function engage() {
    if (!quiet) return
    quiet = false
  }

  function openPanel() {
    // Opened during a dictation without it, the panel takes it over.
    if (phase === "recording") headless = false
    quiet = false
    panelOpen = true
    if (service) service.refresh(true)
  }

  function toggleCard() {
    if (panelOpen) close()
    else openPanel()
  }

  // The Dot said `text` in reply to a message sent from here.
  function showReply(text) {
    if (panelOpen || replyNotifications === "off") return
    if (replyNotifications === "system") {
      if (service) service.notify(text, replyTimeout)
      return
    }
    quiet = true
    panelOpen = true
  }

  // The `dictate` command: starts a dictation, or ends the one going on.
  function dictate() {
    if (phase === "recording") finishDictation()
    else startDictation(!panelOpen)
  }

  function cancelDictation() {
    if (phase !== "recording") return
    dropped = true
    finishDictation()
  }

  function startDictation(hidden) {
    if (!canDictate || phase !== "") return
    headless = hidden === true
    problem = ""
    dropped = false
    sendWhenLanded = false
    phase = "recording"
    service.dictation("start", function(error) {
      if (!error || root.phase !== "recording") return
      root.phase = ""
      root.headless = false
      root.problem = error
      root.openPanel()
    })
  }

  // The dictation types what it heard into the focused window, so the field
  // takes the keyboard first.
  function finishDictation() {
    if (phase !== "recording") return
    phase = "landing"
    if (!headless && !panelOpen) openPanel()
    focusWait.tries = 0
    focusWait.restart()
  }

  function endLanding() {
    landed.stop()
    silence.stop()
    var text = landingField.text
    var drop = dropped
    var go = sendWhenLanded
    var hidden = headless
    phase = ""
    dropped = false
    sendWhenLanded = false
    headless = false
    if (hidden) {
      catcher.text = ""
      if (!drop && /\S/.test(text)) sendUnseen(text)
    } else if (drop) {
      field.text = ""
      close()
    } else if (go && /\S/.test(text)) {
      send()
    }
  }

  // Sends what was dictated with the panel closed. Should it fail, the panel
  // opens with the text still there to send again.
  function sendUnseen(text) {
    if (!service) return
    sendingUnseen = true
    service.send(text, function(error) {
      root.sendingUnseen = false
      // Sent: the icon opens its eyes for a moment.
      if (!error) { sentWink.restart(); return }
      field.text = text
      root.problem = error
      root.openPanel()
    })
  }

  // Enter and the send button. During a dictation they end it and send what
  // was said along with what was written.
  function submit() {
    if (phase === "recording") {
      sendWhenLanded = true
      finishDictation()
    } else {
      send()
    }
  }

  function send() {
    var text = field.text
    if (!service || phase !== "" || !/\S/.test(text)) return
    problem = ""
    phase = "sending"
    service.send(text, function(error) {
      root.phase = ""
      if (error) root.problem = error
      else field.text = ""
    })
  }

  Timer {
    id: focusWait
    property int tries: 0
    interval: 100
    repeat: true
    onTriggered: {
      tries++
      var target = root.landingField
      if (!target.activeFocus && tries < 15) { target.forceActiveFocus(); return }
      stop()
      silence.interval = 30000
      silence.restart()
      if (root.service) root.service.dictation("stop", function(error) {
        if (error) root.problem = error
        // Nothing was said if nothing lands now. Some dictation transcribes
        // after its command returns, and gets longer.
        if (root.phase === "landing" && !landed.running) {
          silence.interval = root.service && root.service.dictationTypesBeforeReturning ? 700 : 10000
          silence.restart()
        }
      })
    }
  }
  // What was said has landed once the field has been still for a moment.
  Timer { id: landed; interval: 600; onTriggered: root.endLanding() }
  // Nothing was heard.
  Timer { id: silence; interval: 30000; onTriggered: root.endLanding() }

  Timer { id: sentWink; interval: 1500 }

  Strings { id: strings; language: String(root.setting("language", "") || "") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    labelVisible: false
    hasVisualContent: true
    fixedWidth: vertical ? -1 : Style.bar.iconSlot
    fixedHeight: vertical ? Style.bar.iconSlot : -1
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton || mouseButton === Qt.RightButton) root.toggleCard()
    }

    Pet {
      id: barPet
      readonly property bool shown: root.petOnBar && ready && source !== ""
      visible: shown
      anchors.centerIn: parent
      // The pet stands low in its frame: raised, it sits level with the icons.
      anchors.verticalCenterOffset: -Math.round(height * 0.1)
      // A frame leaves a little room around the pet: it is drawn a bit larger
      // than an icon to look the size of one.
      height: Math.round(Style.bar.iconCanvas * 1.25)
      width: Math.round(height * frameWidth / frameHeight)
      scale: button.pressScale
      source: root.petOnBar && root.service ? root.service.pet : ""
      mood: root.mood
      playing: button.tooltipHovered || root.panelOpen || sentWink.running || root.mood !== "idle" || act !== ""
    }

    DotIcon {
      visible: !barPet.shown
      anchors.centerIn: parent
      width: Style.bar.iconCanvas
      height: Style.bar.iconCanvas
      scale: button.pressScale
      color: root.listening || root.delivering ? Commons.Color.accent : button.foreground
      awake: button.tooltipHovered || root.listening || root.panelOpen || sentWink.running
      // Still, lit, with animations turned off.
      SequentialAnimation on opacity {
        running: root.delivering && Style.duration(450) > 0
        loops: Animation.Infinite
        alwaysRunToEnd: true
        NumberAnimation { to: 0.35; duration: Style.duration(450); easing.type: Easing.OutCubic }
        NumberAnimation { to: 1; duration: Style.duration(450); easing.type: Easing.OutCubic }
      }
    }
  }

  // What the open panel shows follows the conversation, wherever a message
  // was sent from.
  Timer {
    interval: 5000
    repeat: true
    running: root.panelOpen && root.service !== null
    onTriggered: root.service.refresh()
  }

  // A panel a reply opened goes away by itself, unless the pointer is on it.
  Timer {
    interval: Math.max(1, root.replyTimeout) * 1000
    running: root.replyTimeout > 0 && root.panelOpen && root.quiet && !cardHover.hovered
    onTriggered: root.close()
  }

  // Omarchy's dictation types into whatever has the keyboard. With the panel
  // closed, this takes it for the moment the words arrive, showing nothing.
  PanelWindow {
    visible: root.headless && root.phase === "landing"
    screen: root.QsWindow.window ? root.QsWindow.window.screen : null
    implicitWidth: 1
    implicitHeight: 1
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-dot-dictation"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    TextArea {
      id: catcher
      width: 1
      height: 1
      opacity: 0
      textFormat: TextEdit.PlainText
      background: null
      onTextChanged: if (root.phase === "landing" && text !== "") landed.restart()
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_V && (event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier)) {
          // Omarchy pastes this way when the last window was a terminal.
          catcher.paste()
          event.accepted = true
        }
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.panelOpen
    focusTarget: field
    yielding: root.quiet
    contentWidth: panel.fittedContentWidth(Style.space(root.panelWidth))
    contentHeight: panel.fittedContentHeight(column.implicitHeight - topTrim, Style.space(root.panelHeight))
    // The header starts closer to the top than the card's padding would.
    readonly property real topTrim: Style.space(6)
    // What the panel may be tall, on a screen too short for panelHeight too.
    readonly property real heightCap: availableCardHeight > 0
      ? Math.min(Style.space(root.panelHeight), availableCardHeight) : Style.space(root.panelHeight)

    Column {
      id: column
      y: -panel.topTrim
      width: parent.width
      spacing: Style.space(10)

      HoverHandler { id: cardHover }
      TapHandler {
        acceptedButtons: Qt.AllButtons
        onPressedChanged: if (pressed) root.engage()
      }

      // Holds the header's place when no conversation runs under it.
      Item {
        width: parent.width
        height: header.height
        visible: !conversation.visible
      }

      Text {
        visible: root.messages.length === 0 && !root.signedOut && !root.settingsOpen
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: !root.service || root.service.failed ? strings.t("unreachable")
          : root.service.loaded ? strings.t("empty") : strings.t("loading")
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      // Without a ChatGPT session to borrow from Codex, the panel asks for one.
      Column {
        visible: root.signedOut && !root.settingsOpen
        width: parent.width
        topPadding: Style.space(18)
        bottomPadding: Style.space(14)
        spacing: Style.space(10)

        DotIcon {
          anchors.horizontalCenter: parent.horizontalCenter
          width: Style.space(40)
          height: width
          color: Commons.Color.popups.text
        }

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: strings.t("signInTitle")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          textFormat: Text.PlainText
          text: strings.t(root.service && root.service.codexInstalled ? "signInBody" : "codexMissing")
          color: root.faint
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          width: signInLabel.implicitWidth + Style.space(16) * 2
          height: signInLabel.implicitHeight + Style.space(8) * 2
          radius: height / 2
          color: signInArea.containsMouse ? Util.mix(Commons.Color.accent, Commons.Color.popups.text, 0.15)
            : Commons.Color.accent

          Text {
            id: signInLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t(root.service && root.service.codexInstalled ? "signIn" : "getCodex")
            color: Commons.Color.popups.background
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          MouseArea {
            id: signInArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (root.service) root.service.signIn()
              root.close()
            }
          }
        }
      }

      Flickable {
        id: settingsView
        visible: root.settingsOpen
        width: parent.width
        height: Math.min(contentHeight, Math.max(Style.space(120), panel.heightCap - panel.verticalContentInset
          + panel.topTrim - header.height - column.spacing))
        contentHeight: settingsColumn.implicitHeight + Style.space(6)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Settings {
          id: settingsColumn
          y: Style.space(6)
          width: settingsView.width
          widget: root
          strings: strings
        }
      }

      Conversation {
        id: conversation
        visible: root.messages.length > 0 && !root.settingsOpen
        topInset: header.height + column.spacing
        width: parent.width
        // The room panelHeight leaves once the rest of the panel is in.
        maxHeight: Math.max(Style.space(80) + topInset, panel.heightCap - panel.verticalContentInset + panel.topTrim
          - composer.height - column.spacing
          - (note.visible ? note.height + column.spacing : 0))
        messages: root.messages
        service: root.service
        strings: strings
      }

      // The message box as chatgpt.com draws it: a pill holding the text, a
      // microphone to dictate into it, and a round button to send.
      Rectangle {
        id: composer
        visible: !root.signedOut && !root.settingsOpen
        readonly property real buttonSize: Style.space(26)
        width: parent.width
        height: Math.max(field.implicitHeight, buttonSize + Style.space(5) * 2)
        radius: Math.min(height / 2, Style.space(19))
        color: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.09)

        TextArea {
          id: field
          anchors.left: parent.left
          anchors.right: microphone.left
          anchors.verticalCenter: parent.verticalCenter
          wrapMode: TextEdit.Wrap
          textFormat: TextEdit.PlainText
          readOnly: root.phase === "sending"
          placeholderText: root.phase === "recording" || root.phase === "landing" ? strings.t("listening")
            : root.phase === "sending" ? strings.t("sending") : strings.t("message")
          placeholderTextColor: root.faint
          color: Commons.Color.popups.text
          selectionColor: Style.selectionFillFor(Commons.Color.popups.text, Commons.Color.accent)
          selectedTextColor: Commons.Color.popups.text
          font.family: Qt.application.font.family
          font.pixelSize: Style.font.subtitle
          leftPadding: Style.space(14)
          rightPadding: Style.space(6)
          topPadding: Style.space(8)
          bottomPadding: Style.space(8)
          background: null
          onTextChanged: if (root.phase === "landing" && text !== "") landed.restart()
          onPressed: root.engage()
          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
              if (root.phase === "landing") root.dropped = true
              else root.close()
              event.accepted = true
            } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
              root.submit()
              event.accepted = true
            } else if (event.key === Qt.Key_V && (event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier)) {
              // Omarchy pastes this way when the last window was a terminal.
              field.paste()
              event.accepted = true
            }
          }
        }

        // A click starts a dictation and another ends it, leaving what was
        // said in the field.
        Item {
          id: microphone
          readonly property bool live: root.phase === "recording"
          anchors.right: sendButton.left
          anchors.rightMargin: root.canDictate ? Style.space(8) : 0
          anchors.bottom: sendButton.bottom
          visible: root.canDictate
          width: root.canDictate ? composer.buttonSize : 0
          height: composer.buttonSize

          // While it records: a stop square in a ring, as chatgpt.com draws it,
          // in the text's color: white on a dark theme, dark on a light one.
          Rectangle {
            anchors.fill: parent
            visible: microphone.live
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Commons.Color.popups.text
          }
          // The stop square, its corners a little rounded.
          Rectangle {
            anchors.centerIn: parent
            visible: microphone.live
            // As much room on each side, for it to sit right in the middle.
            width: parent.width - 2 * Math.round(parent.width * 0.32)
            height: width
            radius: Math.max(1, Math.round(width * 0.2))
            color: Commons.Color.popups.text
          }
          Text {
            anchors.centerIn: parent
            visible: !microphone.live
            textFormat: Text.PlainText
            text: "\u{F036C}"
            color: microphoneArea.containsMouse ? Commons.Color.popups.text : root.faint
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
          }
          MouseArea {
            id: microphoneArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: {
              root.engage()
              field.forceActiveFocus()
              if (root.phase === "recording") root.finishDictation()
              else if (root.phase === "") root.startDictation()
            }
          }
        }

        Rectangle {
          id: sendButton
          // During a dictation it ends it and sends what was said.
          readonly property bool ready: root.phase === "recording" || (root.phase === "" && /\S/.test(field.text))
          anchors.right: parent.right
          anchors.rightMargin: Style.space(5)
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(5)
          width: composer.buttonSize
          height: composer.buttonSize
          radius: width / 2
          // With nothing to send it keeps its color, only fainter.
          color: ready ? Commons.Color.accent : Util.mix(composer.color, Commons.Color.accent, 0.4)
          scale: sendArea.pressed && ready ? 0.94 : 1
          Behavior on scale {
            NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
          }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u{F005D}"
            color: Commons.Color.popups.background
            font.family: Style.font.family
            font.pixelSize: Style.font.title
          }
          MouseArea {
            id: sendArea
            anchors.fill: parent
            cursorShape: sendButton.ready ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
              root.engage()
              root.submit()
              field.forceActiveFocus()
            }
          }
        }
      }

      Text {
        id: note
        visible: root.problem !== "" && !root.signedOut
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: root.problem
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }

    Item {
      id: header
      // Over the conversation, which scrolls under its see-through band.
      z: 1
      y: column.y
      width: column.width
      height: Math.max(naming.height, pet.shown ? pet.height : avatar.height)
      // What the Dot, its name and the gear rise by, to sit in the middle of
      // the band, which reaches higher above them than below.
      readonly property real lift: Style.space(3)

      // A see-through band behind the header, from the card's edges down to
      // halfway to what follows.
      Rectangle {
        id: band
        z: -1
        x: -panel.padding
        y: panel.topTrim - panel.padding
        width: parent.width + panel.padding * 2
        height: parent.height - y + column.spacing / 2
        topLeftRadius: Math.max(0, Style.cornerRadius - 1)
        topRightRadius: topLeftRadius
        color: Util.alpha(Qt.darker(Commons.Color.popups.background, 1.35), 0.85)
      }

      Image {
        id: avatar
        readonly property bool ready: status === Image.Ready
        opacity: ready && !pet.shown ? 1 : 0
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -header.lift
        width: Style.space(22)
        height: Style.space(22)
        // The file keeps its path when the avatar changes.
        source: root.service && root.service.avatar
          ? "file://" + root.service.avatar + "?" + root.service.avatarVersion : ""
        sourceSize: Qt.size(Style.space(44), Style.space(44))
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        cache: false
      }
      // A Dot that is a Codex pet moves: it waves when the panel opens,
      // listens to a dictation, works on its answer and cheers when it is
      // in.
      Pet {
        id: pet
        readonly property bool shown: ready && source !== ""
        visible: shown
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -header.lift
        width: Style.space(30)
        height: implicitHeight
        source: root.service ? root.service.pet : ""
        playing: root.panelOpen
        mood: root.mood
      }
      Column {
        id: naming
        // Anchored, for the header to mirror in a right-to-left language.
        anchors.left: parent.left
        anchors.leftMargin: pet.shown ? pet.width + Style.space(6) : avatar.ready ? avatar.width + Style.space(8) : 0
        anchors.verticalCenter: parent.verticalCenter
        // The pet stands low in its frame: the name comes down to it.
        anchors.verticalCenterOffset: (pet.shown ? Math.round(pet.height * 0.08) : 0) - header.lift
        // The name opens the Dot in ChatGPT.
        Text {
          id: title
          textFormat: Text.PlainText
          text: root.dotName
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
          font.underline: titleArea.containsMouse
          MouseArea {
            id: titleArea
            anchors.fill: parent
            anchors.margins: -Style.space(4)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (root.service) root.service.openDot()
              root.close()
            }
          }
          PanelToolTip { visible: titleArea.containsMouse; text: strings.t("open") }
        }
        Text {
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.presence
          color: root.faint
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }
      // The settings, behind a gear, like the Todoist panel's.
      Rectangle {
        id: gear
        anchors.right: parent.right
        // In the middle of the band.
        y: Math.round(band.y + (band.height - height) / 2)
        width: Style.space(26)
        height: width
        radius: Style.cornerRadius
        color: root.settingsOpen ? Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent)
          : gearArea.containsMouse ? Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent) : "transparent"
        GearIcon {
          anchors.centerIn: parent
          width: Style.space(16)
          height: width
          color: root.settingsOpen || gearArea.containsMouse ? Commons.Color.popups.text : root.faint
        }
        MouseArea {
          id: gearArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.settingsOpen = !root.settingsOpen
        }
        PanelToolTip { visible: gearArea.containsMouse; text: strings.t("settings") }
      }
    }
  }
}
