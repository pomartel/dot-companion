import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A click shows the conversation, with a field to write to the Dot; nothing
// goes out until the send button or Enter says so. A reply opens the same
// panel, without taking the keyboard.
//
// `omarchy-shell pomartel.dot-companion dictate`, bound to a key, dictates with the panel
// closed: once to start, once more to send what was said. `dictateStart` and
// `dictateStop` do one each, for a key held down; `dictateCancel` drops it.
//
// Settings, in the widget's shell.json entry:
//   "notifications"             what the Dot says that shows by itself:
//                               "replies" its reply to a message sent from
//                               here (unless set), "always" every new message,
//                               read every minute, "off" nothing
//   "replyIn"                   where it shows: "plugin" opens the panel
//                               (unless set), "system" sends a desktop
//                               notification
//   "replyTimeout"              how many seconds that panel or notification
//                               stays: 8 unless set, up to 600 for the panel
//                               and 8 to 30 for a notification, 0 to leave it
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
  // The pet follows the pointer with its eyes: from when the pointer goes
  // over it to when a message is sent or the panel closes.
  property bool petWatching: false
  // The panel shows the widget's settings instead of the conversation.
  property bool settingsOpen: false
  // The menu under the Dot's name: open in ChatGPT, settings.
  property bool menuOpen: false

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
  // The two settings that took over from "replyNotifications", which said
  // "plugin", "system" or "off" and is still read when they are not set.
  readonly property string notifications: {
    var when = String(setting("notifications", "") || "")
    if (when === "always" || when === "replies" || when === "off") return when
    return String(setting("replyNotifications", "") || "") === "off" ? "off" : "replies"
  }
  readonly property string replyIn: {
    var where = String(setting("replyIn", "") || "")
    if (where === "plugin" || where === "system") return where
    return String(setting("replyNotifications", "") || "") === "system" ? "system" : "plugin"
  }
  // Saves both, the old setting taken out; the defaults are left unset.
  function saveNotifications(when, where) {
    save({notifications: when === "replies" ? null : when, replyIn: where === "plugin" ? null : where,
      replyNotifications: null})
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
  readonly property string presence: service && service.offline ? strings.t("offline")
    : service && service.paused ? strings.t("paused") : ""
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
    else { settingsOpen = false; menuOpen = false; petWatching = false }
  }
  onProblemChanged: if (problem !== "") pet.perform("failed")
  Connections {
    target: root.service
    function onConversationCleared() {
      field.clear()
      catcher.clear()
      root.problem = ""
      root.sendingUnseen = false
      if (root.phase === "recording") root.cancelDictation()
      else if (root.phase === "landing") root.dropped = true
      else root.phase = ""
    }
    // Back online, a send that failed for want of a network no longer says so.
    function onOfflineChanged() {
      if (!root.service.offline && root.problem === strings.t("offlineSend")) root.problem = ""
    }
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

  // Ctrl+. and the menu: the settings, or back to the conversation. The
  // keyboard goes with them, to the settings or to the message box.
  function toggleSettings() {
    menuOpen = false
    settingsOpen = !settingsOpen
    Qt.callLater(function() { if (panelOpen) (settingsOpen ? settingsView : field).forceActiveFocus() })
  }
  function isSettingsKey(event) {
    return event.key === Qt.Key_Period && (event.modifiers & Qt.ControlModifier)
  }

  function openPanel() {
    // Opened during a dictation without it, the panel takes it over.
    if (phase === "recording") headless = false
    quiet = false
    panelOpen = true
    if (service) service.checkContext(true)
  }

  function toggleCard() {
    if (panelOpen) close()
    else openPanel()
  }

  // The Dot said `text`: in reply to a message sent from here, or, when not
  // `prompted`, by itself.
  function showReply(text, prompted) {
    if (panelOpen || notifications === "off" || (!prompted && notifications !== "always")) return
    if (replyIn === "system") {
      if (service) service.notify(text, replyTimeout <= 0 ? 0 : Math.max(8, Math.min(30, replyTimeout)))
      return
    }
    quiet = true
    panelOpen = true
  }

  // The `dictate` command: starts a dictation, or ends the one going on. With
  // the panel open, what was said lands in the message box, to send from
  // there; closed, it goes out unseen.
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
    service.send(text, function(error, code) {
      root.sendingUnseen = false
      // Sent: the icon opens its eyes for a moment.
      if (!error) { sentWink.restart(); return }
      field.text = text
      root.problem = root.failure(error, code)
      // Nothing on screen says so otherwise: the message waits in the panel.
      if (!root.panelOpen) service.notify(root.problem + " " + strings.t("draftKept"), 8)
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

  // What went wrong with a send, in words: offline, the panel's own.
  function failure(error, code) {
    return code === 5 ? strings.t("offlineSend") : error
  }

  function send() {
    var text = field.text
    // Offline, the message stays in the box until the network is back.
    if (!service || service.offline || phase !== "" || !/\S/.test(text)) return
    problem = ""
    phase = "sending"
    petWatching = false
    // The message shows in the conversation at once; the box gets it back
    // should it not go out.
    field.text = ""
    service.send(text, function(error, code) {
      root.phase = ""
      if (!error) return
      root.problem = root.failure(error, code)
      if (field.text === "") field.text = text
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
      // Its eyes stay open while it waits for a reply to a message sent from here.
      awake: button.tooltipHovered || root.listening || root.panelOpen || sentWink.running
        || (root.service !== null && root.service.awaitingReply)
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
    // The header starts at the top of the card, without its padding.
    readonly property real topTrim: panel.padding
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
        text: root.service && root.service.offline ? strings.t("offlineEmpty")
          : !root.service || root.service.failed ? strings.t("unreachable")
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
        // The room the conversation and the message box take, for the panel
        // to keep its height; without a conversation, what the settings need.
        readonly property real room: Math.max(Style.space(120), panel.heightCap - panel.verticalContentInset
          + panel.topTrim - header.height - column.spacing)
        height: root.messages.length > 0
          ? Math.min(room, conversation.height - header.height - column.spacing)
          : Math.min(contentHeight, room)
        contentHeight: settingsColumn.implicitHeight + Style.space(6)
        clip: true
        // Holds the keyboard in the settings, its controls passing on what
        // they do not use.
        Keys.onPressed: function(event) {
          if (root.isSettingsKey(event)) { root.toggleSettings(); event.accepted = true }
          else if (event.key === Qt.Key_Escape) { root.close(); event.accepted = true }
        }
        boundsBehavior: Flickable.StopAtBounds
        Settings {
          id: settingsColumn
          y: Style.space(6)
          width: settingsView.width
          widget: root
          strings: strings
        }
      }

      // The conversation runs under the message box, which floats over its
      // bottom: the messages show around the box as they scroll.
      Item {
        // What the conversation and the box show for, read from what they
        // depend on: an item's `visible` follows its parent's too.
        readonly property bool talking: root.messages.length > 0 && !root.settingsOpen
        readonly property bool writing: !root.signedOut && !root.settingsOpen
        width: parent.width
        height: talking ? conversation.height : writing ? composer.height : 0
        visible: talking || writing

        Conversation {
          id: conversation
          visible: parent.talking
          topInset: header.height + column.spacing
          bottomInset: (root.signedOut ? 0 : composer.height) + column.spacing
          width: parent.width
          // The room panelHeight leaves once the rest of the panel is in.
          maxHeight: Math.max(Style.space(80) + topInset, panel.heightCap - panel.verticalContentInset + panel.topTrim
            - (note.visible ? note.height + column.spacing : 0))
          messages: root.messages
          // Opened by a reply, the panel fits it, until it is clicked.
          replyOnly: root.quiet
          service: root.service
          strings: strings
        }

        // Beside the box's lower half, the card's own background: the
        // messages show only beside its upper half.
        Rectangle {
          z: 0.5
          visible: composer.visible
          anchors.bottom: parent.bottom
          width: parent.width
          height: Math.ceil(composer.height / 2)
          color: Commons.Color.popups.background
        }

        // The message box as chatgpt.com draws it: a pill holding the text and a
        // round button to send.
        Rectangle {
          id: composer
          z: 1
          anchors.bottom: parent.bottom
          visible: parent.writing
          readonly property real buttonSize: Style.space(26)
          width: parent.width
          height: Math.max(field.implicitHeight, buttonSize + Style.space(5) * 2)
          radius: Math.min(height / 2, Style.space(19))
          color: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.09)

          TextArea {
            id: field
            anchors.left: parent.left
            anchors.right: sendButton.left
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            readOnly: root.phase === "sending"
            placeholderText: root.phase === "recording" || root.phase === "landing" ? strings.t("listening")
              : strings.t("message")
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
            // Opened by a reply, the panel leaves the keyboard where it was:
            // the box has the focus within the panel, but shows no cursor
            // until it is clicked.
            onCursorVisibleChanged: if (root.quiet && cursorVisible) cursorVisible = false
            Connections {
              target: root
              function onQuietChanged() { field.cursorVisible = !root.quiet && field.activeFocus }
            }
            Keys.onPressed: function(event) {
              if (root.isSettingsKey(event)) {
                root.engage()
                root.toggleSettings()
                event.accepted = true
              } else if (event.key === Qt.Key_Escape) {
                if (root.phase === "landing") root.dropped = true
                else root.close()
                event.accepted = true
              } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                root.submit()
                event.accepted = true
              } else if (event.matches(StandardKey.Copy) && field.selectedText === "" && conversation.copySelection()) {
                // What is selected in a bubble, the box holding the keyboard.
                event.accepted = true
              } else if (event.key === Qt.Key_V && (event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier)) {
                // Omarchy pastes this way when the last window was a terminal.
                field.paste()
                event.accepted = true
              }
            }
          }

          Rectangle {
            id: sendButton
            // During a dictation it ends it and sends what was said.
            // Offline, it stays off otherwise.
            readonly property bool ready: root.phase === "recording"
              || (root.phase === "" && /\S/.test(field.text) && !(root.service && root.service.offline))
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
      // Over the conversation, which scrolls under it: no background, only
      // the Dot centred above its name.
      z: 1
      y: column.y
      width: column.width
      height: badge.y + badge.height
      // Whatever room an avatar leaves around itself, the Dot stands this far
      // from the top, and `figure` is where it ends.
      readonly property real gap: Style.space(8)
      readonly property real figure: pet.shown ? gap + pet.figureBottom - pet.figureTop
        : avatar.ready ? gap + avatar.drawnBottom - avatar.drawnTop : 0
      // Pressed, the Dot and its name give a little, as on chatgpt.com.
      property real pressScale: titleArea.pressed || figureArea.pressed ? 0.95 : 1
      Behavior on pressScale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
      component Give: Scale {
        required property Item target
        origin.x: header.width / 2 - target.x
        origin.y: header.height / 2 - target.y
        xScale: header.pressScale
        yScale: header.pressScale
      }

      Image {
        id: avatar
        readonly property bool ready: status === Image.Ready
        opacity: ready && avatarOpaque.measured && !pet.shown ? 1 : 0
        anchors.horizontalCenter: parent.horizontalCenter
        // Its drawn part, within the square the image is fitted in.
        readonly property real drawnTop: (height - paintedHeight) / 2 + avatarOpaque.bounds.y * paintedHeight
        readonly property real drawnBottom: drawnTop + avatarOpaque.bounds.height * paintedHeight
        y: Math.round(header.gap - drawnTop)
        width: Style.space(44)
        height: Style.space(44)
        // The file keeps its path when the avatar changes.
        source: root.service && root.service.avatar
          ? "file://" + root.service.avatar + "?" + root.service.avatarVersion : ""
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
      // A Dot that is a Codex pet moves: it waves when the panel opens,
      // listens to a dictation, works on its answer and cheers when it is
      // in.
      Pet {
        id: pet
        readonly property bool shown: ready && source !== ""
        visible: shown
        opacity: measured ? 1 : 0
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(header.gap - figureTop)
        width: Style.space(60)
        height: implicitHeight
        source: root.service ? root.service.pet : ""
        playing: root.panelOpen
        mood: root.mood
        // Once the pointer has been over it, it follows it anywhere on the
        // card, until a message is sent.
        looking: root.panelOpen && root.petWatching && cardHover.hovered
        lookAt: looking ? pet.mapFromItem(column, cardHover.point.position.x, cardHover.point.position.y) : Qt.point(0, 0)
        transform: Give { target: pet }
      }
      // The name, in a rounded frame under the Dot, opens it in ChatGPT.
      Rectangle {
        id: badge
        anchors.horizontalCenter: parent.horizontalCenter
        // As on chatgpt.com, the badge hides only the soles of a pet's feet.
        y: header.figure > 0 ? Math.round(header.figure + (pet.shown ? -Style.space(2) : Style.space(2))) : 0
        width: naming.implicitWidth + Style.space(24)
        height: naming.implicitHeight + Style.space(8)
        radius: height / 2
        color: Commons.Color.popups.background
        border.width: 1
        border.color: Util.alpha(Commons.Color.popups.text, titleArea.containsMouse || root.menuOpen ? 0.35 : 0.18)
        transform: Give { target: badge }
        Row {
          id: naming
          anchors.centerIn: parent
          spacing: Style.space(6)
          Text {
            id: title
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.dotName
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
            text: root.presence
            color: root.faint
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
            rotation: root.menuOpen ? 180 : 0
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
          onClicked: root.menuOpen = !root.menuOpen
        }
      }
      // In the settings, a way back to the conversation, level with the Dot.
      Rectangle {
        id: back
        visible: root.settingsOpen
        anchors.left: parent.left
        y: Math.round(header.figure > 0 ? (header.gap + header.figure - height) / 2 : badge.y + (badge.height - height) / 2)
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
          onClicked: root.toggleSettings()
        }
        PanelToolTip { visible: backArea.containsMouse; text: strings.t("back") }
      }
      // The Dot itself opens the same menu.
      MouseArea {
        id: figureArea
        x: Math.round((parent.width - width) / 2)
        y: header.gap
        width: pet.shown ? pet.width : avatar.width
        height: header.figure - header.gap
        visible: header.figure > 0
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.menuOpen = !root.menuOpen
        // The pointer over the Dot catches its eye, as on chatgpt.com.
        onContainsMouseChanged: if (containsMouse) root.petWatching = true
      }
    }

    // A click anywhere else closes the menu.
    MouseArea {
      z: 2
      visible: root.menuOpen
      x: -panel.padding
      y: column.y
      width: parent.width + panel.padding * 2
      height: parent.height + panel.padding * 2
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onPressed: root.menuOpen = false
    }

    BorderSurface {
      id: menu
      z: 3
      visible: root.menuOpen
      width: Math.max(Style.space(150), Math.max(openRow.contentWidth, settingsRow.contentWidth)) + padding * 2
      height: menuColumn.implicitHeight + padding * 2
      x: Math.round(header.x + (header.width - width) / 2)
      y: header.y + header.height + Style.space(4)
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
      padding: Style.spacing.sm

      Column {
        id: menuColumn
        x: menu.contentLeftInset
        y: menu.contentTopInset
        width: menu.width - menu.contentLeftInset - menu.contentRightInset
        PopupMenuRow {
          id: openRow
          text: strings.t("open")
          onTriggered: {
            root.menuOpen = false
            if (root.service) root.service.openDot()
            root.close()
          }
        }
        PopupMenuRow {
          id: settingsRow
          // In the settings, the same row leads back.
          text: strings.t(root.settingsOpen ? "back" : "settings")
          onTriggered: root.toggleSettings()
        }
      }
    }
  }
}
