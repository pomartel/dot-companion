import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "Shortcuts.js" as Shortcuts

// A click shows the conversation, with a field to write to the Dot; nothing
// goes out until the send button or Enter says so. A reply opens the same
// panel, without taking the keyboard.
//
// `omarchy-shell pomartel.dot-companion dictate`, bound to a key, dictates with the panel
// closed: once to start, once more to send what was said. `dictateStart` and
// `dictateStop` do one each, for a key held down; `dictateCancel` drops it.
//
// Its settings, in the widget's shell.json entry, are listed in the README.
BarWidget {
  id: root

  // Secondary text, readable on light themes too.
  readonly property color faint: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.62)
  moduleName: "pomartel.dot-companion"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor(moduleName) : null
  // Omarchy's Do Not Disturb: the panel does not open by itself while it is on.
  // System notifications need no check, the shell holds them back itself.
  readonly property bool doNotDisturb: service ? service.doNotDisturb : false
  // A later phone exchange can arrive on the same page as the reply.
  // A quiet card ends at the reply that opened it until the user engages.
  property string replyId: ""
  readonly property var messages: {
    if (!service) return []
    if (!quiet || !replyId) return service.messages
    var last = service.messages.findIndex(function(m) { return m.id === root.replyId })
    return service.messages.slice(0, last + 1)
  }
  readonly property string dotName: service && service.name ? service.name : strings.t("title")
  property bool panelOpen: false
  // The pet follows the pointer with its eyes: from when the pointer goes
  // over it to when a message is sent or the panel closes.
  property bool petWatching: false
  // The panel shows the widget's settings instead of the conversation.
  property bool settingsOpen: false
  // The menu under the Dot's name: open in ChatGPT, settings.
  property bool menuOpen: false
  // The menu over the message box, as on chatgpt.com: add photos and files,
  // take a screenshot. `addChoice` is the row the arrow keys are on.
  property bool addMenuOpen: false
  property int addChoice: -1
  // The desktop's file chooser is open: the panel stays, and lets it have
  // the keyboard and the pointer.
  property bool picking: false
  // A screenshot is being taken: the panel steps aside for it.
  property bool shooting: false
  readonly property var attachments: service ? service.attachments : []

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
  // A message from the box is going out.
  property bool sending: false
  // "recording" while the microphone listens, "landing" while the dictated
  // text is on its way to the field, "sending" while a message goes out.
  readonly property string phase: sending ? "sending" : dictation.stage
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
  readonly property int replyTimeout: Model.notificationSeconds(setting("replyTimeout", Model.SYSTEM_MIN), false)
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
  // A dictation started with the panel closed: what was said lands in a field
  // that is not shown, and goes out at once.
  readonly property bool headless: dictation.headless
  readonly property bool canDictate: dictation.available
  readonly property var landingField: dictation.landingField
  // What was dictated with the panel closed is on its way out.
  property bool sendingUnseen: false
  // The bar icon shows a dictation the closed panel cannot: lit while it
  // records, fading in and out until the message is sent.
  readonly property bool listening: headless && phase === "recording"
  readonly property bool delivering: (headless && phase === "landing") || sendingUnseen
  // Escape during a dictation: what was said is dropped when it lands.
  readonly property bool dropped: dictation.dropped
  property string problem: ""
  readonly property bool signedOut: service !== null && service.signedOut

  function loadDraft() {
    var text = service ? service.draft : ""
    if (composer.field.text !== text) composer.field.text = text
  }

  onServiceChanged: {
    if (service) service.registerWidget(root)
    Qt.callLater(root.loadDraft)
  }
  onPanelOpenChanged: {
    if (panelOpen) header.pet.perform("waving")
    else {
      settingsOpen = false; menuOpen = false; addMenuOpen = false; petWatching = false
      if (service) service.flushDraft()
    }
  }
  onProblemChanged: if (problem !== "") header.pet.perform("failed")
  Connections {
    target: root.service
    function onDraftChanged() { root.loadDraft() }
    function onConversationCleared() {
      composer.field.clear()
      root.problem = ""
      root.sendingUnseen = false
      root.sending = false
      root.picking = false
      root.shooting = false
      shotDelay.stop()
      dictation.forget()
    }
    // Back online, a send that failed for want of a network no longer says so.
    function onOfflineChanged() {
      if (!root.service.offline && root.problem === strings.t("offlineSend")) root.problem = ""
    }
    function onReplied() { header.pet.perform("cheering"); barPet.perform("cheering") }
    function onAttachmentFailed(problem) {
      root.problem = root.errorText(problem)
    }
  }
  Component.onCompleted: if (service) service.registerWidget(root)
  Component.onDestruction: if (service) service.unregisterWidget(root)

  function close() {
    // Text still on its way would be typed into the window underneath.
    if (dictation.stage !== "") { dictation.drop(); return }
    panelOpen = false
    quiet = false
  }

  // A click in a panel a reply opened makes it an ordinary one.
  function engage() {
    if (!quiet) return
    quiet = false
  }

  // Ctrl+, and the menu: the settings, or back to the conversation. The
  // keyboard goes with them, to the settings or to the message box.
  function toggleSettings() {
    menuOpen = false
    settingsOpen = !settingsOpen
    Qt.callLater(function() { if (panelOpen) (settingsOpen ? settingsView : composer.field).forceActiveFocus() })
  }

  // The menu over the message box, and what its rows do.
  function toggleAddMenu() {
    menuOpen = false
    addChoice = -1
    addMenuOpen = !addMenuOpen
  }
  function chooseAdd(index) {
    addMenuOpen = false
    if (index === 0) pickFiles()
    else if (index === 1) takeScreenshot()
  }
  function atFileLimit() {
    if (attachments.length < service.attachmentLimit) return false
    problem = strings.t("fileLimit").arg(service.attachmentLimit)
    return true
  }
  function pickFiles() {
    if (!service || picking || atFileLimit()) return
    problem = ""
    picking = service.pickFiles(strings.t("addFiles"), function(paths) {
      root.picking = false
      if (paths.length && root.service) root.service.attach(paths, false)
      if (root.panelOpen) composer.field.forceActiveFocus()
    })
  }
  // The panel closes for the picture, and opens again with it in the box.
  function takeScreenshot() {
    if (!service || shooting || atFileLimit()) return
    problem = ""
    shotDelay.generation = service.generation
    shooting = true
    panelOpen = false
    quiet = false
    shotDelay.restart()
  }
  Timer {
    id: shotDelay
    property int generation: 0
    // Long enough for the panel to be gone from what is captured.
    interval: Style.duration(250) + 100
    onTriggered: {
      if (!root.service || generation !== root.service.generation) { root.shooting = false; return }
      root.shooting = root.service.screenshot(generation, function(path) {
        root.shooting = false
        root.openPanel()
        if (path && root.service) root.service.attach([path], true)
      })
      if (!root.shooting) root.openPanel()
    }
  }

  function openPanel() {
    // Opened during a dictation without it, the panel takes it over.
    dictation.show()
    quiet = false
    panelOpen = true
    if (service) service.checkContext(true)
  }

  function toggleCard() {
    if (panelOpen) close()
    else openPanel()
  }

  // The right click: the panel open on its settings, closed when they show.
  function toggleSettingsCard() {
    if (panelOpen && settingsOpen) { close(); return }
    if (!panelOpen) openPanel()
    if (!panelOpen) return
    engage()
    if (!settingsOpen) toggleSettings()
  }

  // The Dot said `text`: in reply to a message sent from here, or, when not
  // `prompted`, by itself.
  function showReply(text, prompted, id) {
    if (panelOpen || notifications === "off" || (!prompted && notifications !== "always")) return
    if (replyIn === "system") {
      if (service) service.notify(text, Model.notificationSeconds(replyTimeout, true))
      return
    }
    if (doNotDisturb) return
    replyId = id || ""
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

  function cancelDictation() { dictation.cancel() }
  function startDictation(hidden) {
    if (!dictation.available || phase !== "") return
    problem = ""
    dictation.start(root, hidden)
  }
  function finishDictation() { dictation.finish(false) }
  // Dictated text typed into the message box.
  function heard(text) { dictation.heard(text) }

  // Sends what was dictated with the panel closed. Should it fail, the panel
  // opens with the text still there to send again.
  function sendUnseen(text) {
    if (!service) return
    sendingUnseen = true
    // Files waiting in the box are not sent unseen: they wait for the panel.
    service.send(text, function(error, code) {
      root.sendingUnseen = false
      // Sent: the icon opens its eyes for a moment.
      if (!error) { sentWink.restart(); return }
      composer.field.text = /\S/.test(composer.field.text) ? composer.field.text + "\n\n" + text : text
      root.problem = root.failure(error, code)
      // Nothing on screen says so otherwise: the message waits in the panel.
      if (!root.panelOpen) service.notify(root.problem + " " + strings.t("draftKept"), 8)
      root.openPanel()
    }, true)
  }

  // Enter and the send button. During a dictation they end it and send what
  // was said along with what was written.
  function submit() {
    if (phase === "recording") dictation.finish(true)
    else send()
  }

  function errorText(key) { return strings.error(key) }
  function failure(error, code) {
    if (code === 3) return strings.t("signInTitle")
    return code === 5 ? strings.t("offlineSend") : errorText(error)
  }

  function send() {
    var text = composer.field.text
    // Offline, the message stays in the box until the network is back; it
    // waits too for its files to be in.
    if (!service || service.offline || phase !== "" || service.uploading || service.uploadFailed
        || (!/\S/.test(text) && attachments.length === 0)) return
    problem = ""
    sending = true
    petWatching = false
    // The message shows in the conversation at once; the box gets it back
    // should it not go out.
    service.send(text, function(error, code) {
      root.sending = false
      if (!error) return
      if (code !== 3) root.problem = root.failure(error, code)
      if (composer.field.text === "") composer.field.text = text
    })
    if (sending) composer.field.clear()
  }

  Dictation {
    id: dictation
    service: root.service
    field: composer.field
    screen: root.QsWindow.window ? root.QsWindow.window.screen : null
    onStageChanged: {
      if (stage === "" && root.service && root.service.dictationOwner === root) root.service.dictationOwner = null
    }
    onStartFailed: function(error) {
      root.problem = root.errorText(error)
      root.openPanel()
    }
    onStopFailed: function(error) { root.problem = root.errorText(error) }
    onWantsPanel: if (!root.panelOpen) root.openPanel()
    // What was said: out of sight, it goes out at once; in the box, it stays
    // there, or goes out when the send button ended the dictation.
    onDone: function(text, hidden, dropped, sendNow) {
      if (hidden) {
        if (!dropped && /\S/.test(text)) root.sendUnseen(text)
      } else if (dropped) {
        root.loadDraft()
        root.close()
      } else {
        if (root.service) root.service.setDraft(text)
        if (sendNow && /\S/.test(text)) root.send()
      }
    }
  }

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
    // A right click goes straight to the settings.
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.toggleCard()
      else if (mouseButton === Qt.RightButton) root.toggleSettingsCard()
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
      // Its eyes stay open through a dictation and while it waits for a reply
      // to a message sent from here.
      awake: button.tooltipHovered || root.listening || root.delivering || root.panelOpen || sentWink.running
        || (root.service !== null && root.service.awaitingReply)
      // It breathes while a dictation goes out, lit, and while a reply is
      // awaited, in its usual color; still with animations off.
      SequentialAnimation on opacity {
        running: (root.delivering || (root.service !== null && root.service.awaitingReply))
          && Style.duration(2000) > 0
        loops: Animation.Infinite
        alwaysRunToEnd: true
        NumberAnimation { to: 0.5; duration: Style.duration(2000); easing.type: Easing.InOutSine }
        NumberAnimation { to: 1; duration: Style.duration(2000); easing.type: Easing.InOutSine }
      }
    }
  }

  // A panel a reply opened goes away by itself, unless the pointer is on it.
  Timer {
    interval: Math.max(1, root.replyTimeout) * 1000
    running: root.replyTimeout > 0 && root.panelOpen && root.quiet && !cardHover.hovered
    onTriggered: root.close()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.panelOpen
    focusTarget: composer.field
    yielding: root.quiet || root.picking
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
        id: emptyState
        visible: root.messages.length === 0 && !root.signedOut && !root.settingsOpen
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: root.service && root.service.offline ? strings.t("offlineEmpty")
          : !root.service ? strings.t("unreachable") : root.service.failed ? root.errorText(root.service.fetchProblem)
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
          ? Math.min(room, conversation.height - conversation.topInset)
          : Math.min(contentHeight, room)
        contentHeight: settingsColumn.implicitHeight + Style.space(6)
        clip: true
        // Holds the keyboard in the settings, its controls passing on what
        // they do not use.
        Keys.onPressed: function(event) {
          if (Shortcuts.isSettings(event)) { root.toggleSettings(); event.accepted = true }
          else if (event.key === Qt.Key_Escape) { root.close(); event.accepted = true }
        }
        boundsBehavior: Flickable.StopAtBounds
        Settings {
          id: settingsColumn
          y: Style.space(6)
          width: settingsView.width
          widget: root
          strings: strings
          home: settingsView
        }
      }

      // The conversation runs under the message box, which floats over its
      // bottom: the messages show around the box as they scroll.
      Item {
        id: talk
        // What the conversation and the box show for, read from what they
        // depend on: an item's `visible` follows its parent's too.
        readonly property bool talking: root.messages.length > 0 && !root.settingsOpen
        readonly property bool writing: !root.signedOut && !root.settingsOpen && !!root.service && !!root.service.account
        width: parent.width
        readonly property real headroom: header.height + column.spacing
        readonly property real limit: Math.max(Style.space(80) + headroom, panel.heightCap - panel.verticalContentInset
          + panel.topTrim - (note.visible ? note.height + column.spacing : 0))
        height: talking ? conversation.y + conversation.height : writing ? composer.height : 0
        visible: talking || writing

        Conversation {
          id: conversation
          visible: parent.talking
          // With two scrollable areas, keep the title clear of links and
          // messages even when the available height is small.
          y: composer.scrolling ? talk.headroom : 0
          topInset: talk.headroom - y
          bottomInset: (root.signedOut ? 0 : composer.height) + column.spacing
          width: parent.width
          maxHeight: talk.limit - y
          active: root.panelOpen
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

        Composer {
          id: composer
          // Leave room for the header and one visible reply. When there
          // are no messages the empty-state label occupies that space.
          maxHeight: Math.min(Style.space(240), talk.limit - talk.headroom - column.spacing
            - (root.messages.length ? Style.space(32) : emptyState.implicitHeight))
          z: 1
          anchors.bottom: parent.bottom
          visible: parent.writing
          width: parent.width
          widget: root
          strings: strings
          conversation: conversation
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

    PanelHeader {
      id: header
      z: 1
      y: column.y
      width: column.width
      widget: root
      strings: strings
      hover: cardHover
      hoverArea: column
    }

    // A click anywhere else closes the menus.
    MouseArea {
      z: 2
      visible: root.menuOpen || root.addMenuOpen
      x: -panel.padding
      y: column.y
      width: parent.width + panel.padding * 2
      height: parent.height + panel.padding * 2
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onPressed: { root.menuOpen = false; root.addMenuOpen = false }
    }

    AddMenu {
      z: 3
      visible: root.addMenuOpen
      x: column.x
      y: column.y + talk.y + composer.y - height - Style.space(6)
      width: column.width
      widget: root
      strings: strings
    }

    DotMenu {
      id: menu
      z: 3
      visible: root.menuOpen
      x: Math.round(header.x + (header.width - width) / 2)
      y: header.y + header.height + Style.space(4)
      widget: root
      strings: strings
    }
  }
}
