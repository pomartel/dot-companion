import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick.Shapes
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
  // Omarchy's Do Not Disturb: the panel does not open by itself while it is on.
  // System notifications need no check, the shell holds them back itself.
  readonly property bool doNotDisturb: service ? service.doNotDisturb : false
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

  function loadDraft() {
    var text = service ? service.draft : ""
    if (field.text !== text) field.text = text
  }

  onServiceChanged: {
    if (service) service.registerWidget(root)
    Qt.callLater(root.loadDraft)
  }
  onPanelOpenChanged: {
    if (panelOpen) pet.perform("waving")
    else {
      settingsOpen = false; menuOpen = false; addMenuOpen = false; petWatching = false
      if (service) service.flushDraft()
    }
  }
  onProblemChanged: if (problem !== "") pet.perform("failed")
  Connections {
    target: root.service
    function onDraftChanged() { root.loadDraft() }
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
    function onAttachmentFailed(problem) {
      root.problem = problem === "offline" ? strings.t("offlineFile") : problem
    }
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
  function pickFiles() {
    if (!service || picking || attachments.length >= service.attachmentLimit) return
    problem = ""
    picking = true
    service.pickFiles(strings.t("addFiles"), function(paths) {
      root.picking = false
      if (paths.length && root.service) root.service.attach(paths, false)
      if (root.panelOpen) field.forceActiveFocus()
    })
  }
  // The panel closes for the picture, and opens again with it in the box.
  function takeScreenshot() {
    if (!service || shooting || attachments.length >= service.attachmentLimit) return
    problem = ""
    shooting = true
    panelOpen = false
    quiet = false
    shotDelay.restart()
  }
  Timer {
    id: shotDelay
    // Long enough for the panel to be gone from what is captured.
    interval: Style.duration(250) + 100
    onTriggered: root.service.screenshot(function(path) {
      root.shooting = false
      root.openPanel()
      if (path && root.service) root.service.attach([path], true)
    })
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
  function showReply(text, prompted) {
    if (panelOpen || notifications === "off" || (!prompted && notifications !== "always")) return
    if (replyIn === "system") {
      if (service) service.notify(text, replyTimeout <= 0 ? 0 : Math.max(8, Math.min(30, replyTimeout)))
      return
    }
    if (doNotDisturb) return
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
      loadDraft()
      close()
    } else {
      if (service) service.setDraft(text)
      if (go && /\S/.test(text)) send()
    }
  }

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
      field.text = /\S/.test(field.text) ? field.text + "\n\n" + text : text
      root.problem = root.failure(error, code)
      // Nothing on screen says so otherwise: the message waits in the panel.
      if (!root.panelOpen) service.notify(root.problem + " " + strings.t("draftKept"), 8)
      root.openPanel()
    }, true)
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
    // Offline, the message stays in the box until the network is back; it
    // waits too for its files to be in.
    if (!service || service.offline || phase !== "" || service.uploading
        || (!/\S/.test(text) && attachments.length === 0)) return
    problem = ""
    phase = "sending"
    petWatching = false
    // The message shows in the conversation at once; the box gets it back
    // should it not go out.
    service.send(text, function(error, code) {
      root.phase = ""
      if (!error) return
      root.problem = root.failure(error, code)
      if (field.text === "") field.text = text
    })
    if (phase === "sending") field.clear()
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

  // The files added show as tiles this size in the message box.
  readonly property real tileSize: Style.space(64)
  function fileUrl(path) { return "file://" + String(path).split("/").map(encodeURIComponent).join("/") }

  // chatgpt.com's pictures, drawn in the theme's colors.
  readonly property var icons: ({
    plus: "M10 3.328c.375 0 .672.297.672.672v5.328H16c.375 0 .672.297.672.672a.667.667 0 0 1-.672.672h-5.328V16a.667.667 0 0 1-.672.672.667.667 0 0 1-.672-.672v-5.328H4A.667.667 0 0 1 3.328 10c0-.375.297-.672.672-.672h5.328V4c0-.375.297-.672.672-.672",
    paperclip: "M6.138 10.163V4.5c0-1.8 1.4-3.187 3.2-3.187 1.812 0 3.212 1.4 3.212 3.212v5.638c0 2.575-1.975 4.525-4.55 4.525-2.562 0-4.525-1.963-4.525-4.525V5.838c0-.3.237-.525.525-.525a.52.52 0 0 1 .525.525v4.325c0 1.987 1.487 3.475 3.475 3.475 2 0 3.5-1.488 3.5-3.475V4.525c0-1.225-.937-2.162-2.162-2.162s-2.15.925-2.15 2.137v5.663c0 .475.35.812.812.812a.79.79 0 0 0 .813-.812V5.838c0-.3.224-.525.524-.525a.52.52 0 0 1 .526.525v4.325c0 1.05-.813 1.862-1.863 1.862a1.836 1.836 0 0 1-1.862-1.862",
    camera: "M8 5.475A2.93 2.93 0 0 1 10.925 8.4 2.93 2.93 0 0 1 8 11.325 2.93 2.93 0 0 1 5.075 8.4 2.93 2.93 0 0 1 8 5.475m0 1.05A1.87 1.87 0 0 0 6.125 8.4c0 1.038.838 1.875 1.875 1.875A1.87 1.87 0 0 0 9.875 8.4 1.87 1.87 0 0 0 8 6.525M9.425 1.888c.763 0 1.45.462 1.738 1.175l.187.5h.788a2.387 2.387 0 0 1 2.387 2.387v5.6a2.387 2.387 0 0 1-2.387 2.388H3.875a2.38 2.38 0 0 1-2.387-2.4l.025-5.6A2.385 2.385 0 0 1 3.9 3.563h.75l.2-.5a1.84 1.84 0 0 1 1.725-1.176zm-2.85 1.05c-.337 0-.637.2-.75.512l-.3.725a.68.68 0 0 1-.637.438H3.9c-.737 0-1.337.587-1.337 1.337l-.025 5.587c0 .75.6 1.35 1.337 1.35h8.263c.737 0 1.337-.6 1.337-1.337v-5.6c0-.738-.6-1.338-1.337-1.338h-1.026a.68.68 0 0 1-.637-.437l-.3-.725a.79.79 0 0 0-.75-.513z",
    document: "M9.5 1.813c.675 0 1.313.262 1.788.737l1.5 1.488c.474.474.737 1.124.737 1.787v5.837c0 1.4-1.125 2.525-2.525 2.525H5a2.52 2.52 0 0 1-2.525-2.524V4.337c0-1.4 1.125-2.524 2.525-2.524zM5 2.863a1.47 1.47 0 0 0-1.475 1.475v7.325c0 .812.663 1.475 1.475 1.475h6c.813 0 1.475-.663 1.475-1.475v-4.8h-1.812A1.857 1.857 0 0 1 8.813 5V2.863zM9.863 5c0 .45.362.813.8.813h1.812a1.5 1.5 0 0 0-.437-1.025l-1.488-1.5a1.5 1.5 0 0 0-.687-.388z",
    xmark: "M10.963 4.3a.506.506 0 0 1 .737 0c.213.2.213.538 0 .738L8.738 8l2.962 2.963c.213.2.213.537 0 .737a.506.506 0 0 1-.737 0L8 8.738 5.038 11.7a.506.506 0 0 1-.738 0 .506.506 0 0 1 0-.737L7.263 8 4.3 5.038a.506.506 0 0 1 0-.738.506.506 0 0 1 .737 0L8 7.263z"
  })

  // One of those pictures, `size` wide, from its `box`-wide square.
  component Glyph: Item {
    id: glyph
    property string path: ""
    property color tint: "black"
    property real size: 16
    property real box: 16
    width: size
    height: size
    Shape {
      width: glyph.box
      height: glyph.box
      anchors.centerIn: parent
      scale: glyph.size / glyph.box
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        fillColor: glyph.tint
        fillRule: ShapePath.OddEvenFill
        strokeWidth: -1
        PathSvg { path: glyph.path }
      }
    }
  }

  // A file still going in: a faint ring, a quarter of it turning.
  component Spinner: Shape {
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
      strokeColor: Util.alpha(Commons.Color.popups.text, 0.25)
      strokeWidth: Style.space(2)
      fillColor: "transparent"
      PathAngleArc { centerX: Style.space(9); centerY: Style.space(9); radiusX: Style.space(8); radiusY: Style.space(8); startAngle: 0; sweepAngle: 360 }
    }
    ShapePath {
      strokeColor: Commons.Color.popups.text
      strokeWidth: Style.space(2)
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathAngleArc { centerX: Style.space(9); centerY: Style.space(9); radiusX: Style.space(8); radiusY: Style.space(8); startAngle: -90; sweepAngle: 90 }
    }
  }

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
  // was sent from. While a reply is awaited, the service reads it sooner.
  Timer {
    interval: 5000
    repeat: true
    running: root.panelOpen && root.service !== null && !root.service.watching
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
        id: talk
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

        // The message box as chatgpt.com draws it: a pill holding a button to
        // add files, the text and a round button to send. With files added,
        // it grows: their tiles on top, the text under them, the buttons
        // along the bottom.
        Rectangle {
          id: composer
          z: 1
          anchors.bottom: parent.bottom
          visible: parent.writing
          readonly property real buttonSize: Style.space(26)
          readonly property real pad: Style.space(5)
          readonly property bool expanded: root.attachments.length > 0
          width: parent.width
          height: expanded ? tray.y + tray.height + field.implicitHeight + buttonSize + pad
            : Math.max(field.implicitHeight, buttonSize + pad * 2)
          radius: Math.min(height / 2, Style.space(19))
          color: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.09)

          // The files added, in a row of tiles that scrolls sideways: an
          // image shows itself, a file its name.
          ListView {
            id: tray
            visible: composer.expanded
            x: Style.space(9)
            y: Style.space(7)
            width: parent.width - x * 2
            height: composer.expanded ? root.tileSize + Style.space(2) : 0
            orientation: ListView.Horizontal
            spacing: Style.space(8)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.attachments

            delegate: Item {
              id: tile
              required property var modelData
              readonly property bool pictured: modelData.image && thumb.status !== Image.Error
              width: root.tileSize + Style.space(2)
              height: tray.height
              HoverHandler { id: tileHover }

              ClippingRectangle {
                id: face
                y: Style.space(2)
                width: root.tileSize
                height: width
                radius: Style.space(12)
                color: Commons.Color.popups.background

                Image {
                  id: thumb
                  anchors.fill: parent
                  visible: tile.pictured
                  source: tile.modelData.image ? root.fileUrl(tile.modelData.path) : ""
                  // Read large enough to cover the square on its short side, on
                  // a screen of up to three pixels a point: a wide one read only
                  // by its width would come out too low and be blown up.
                  sourceSize: Qt.size(Math.ceil(root.tileSize * 3), Math.ceil(root.tileSize * 3))
                  fillMode: Image.PreserveAspectCrop
                  smooth: true
                  mipmap: true
                  asynchronous: true
                }

                // A file: a page, and its name along the bottom.
                Glyph {
                  visible: !tile.pictured
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: Math.round(parent.height * 0.3 - height / 2)
                  size: Style.space(16)
                  tint: Commons.Color.popups.text
                  path: root.icons.document
                }
                Text {
                  visible: !tile.pictured
                  x: Style.space(7)
                  width: parent.width - x * 2
                  anchors.bottom: parent.bottom
                  anchors.bottomMargin: Style.space(7)
                  elide: Text.ElideMiddle
                  textFormat: Text.PlainText
                  text: tile.modelData.name
                  color: Commons.Color.popups.text
                  font.family: Qt.application.font.family
                  font.pixelSize: Style.font.caption
                }

                // Still going in: dimmed, with a spinner.
                Rectangle {
                  anchors.fill: parent
                  visible: tile.modelData.state === "uploading"
                  color: Util.alpha(Commons.Color.popups.background, 0.55)
                  Spinner { anchors.centerIn: parent; running: parent.visible }
                }
              }

              // Its edge, stronger under the pointer.
              Rectangle {
                y: face.y
                width: face.width
                height: face.height
                radius: face.radius
                color: tileHover.hovered ? Util.alpha(Commons.Color.popups.text, 0.05) : "transparent"
                border.width: 1
                border.color: Util.alpha(Commons.Color.popups.text, tileHover.hovered ? 0.25 : 0.12)
              }

              // A little round button on its corner takes it out.
              Rectangle {
                x: face.width - width + Style.space(2)
                y: 0
                width: Style.space(16)
                height: width
                radius: width / 2
                color: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.16)
                opacity: tileHover.hovered ? 1 : 0
                Glyph {
                  anchors.centerIn: parent
                  size: Style.space(12)
                  tint: Commons.Color.popups.text
                  path: root.icons.xmark
                }
                MouseArea {
                  anchors.fill: parent
                  enabled: parent.opacity > 0
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.engage()
                    if (root.service) root.service.detach(tile.modelData.key)
                    field.forceActiveFocus()
                  }
                }
                Accessible.role: Accessible.Button
                Accessible.name: strings.t("removeFile").arg(tile.modelData.name)
              }
            }
          }

          // The "+" opens the menu of what can be added.
          Rectangle {
            id: plusButton
            x: composer.pad
            anchors.bottom: parent.bottom
            anchors.bottomMargin: composer.pad
            width: composer.buttonSize
            height: width
            radius: width / 2
            color: plusArea.containsMouse || root.addMenuOpen
              ? Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent) : "transparent"
            Glyph {
              anchors.centerIn: parent
              size: Style.space(18)
              box: 20
              tint: Commons.Color.popups.text
              path: root.icons.plus
            }
            MouseArea {
              id: plusArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.engage()
                root.toggleAddMenu()
                field.forceActiveFocus()
              }
            }
            Accessible.role: Accessible.Button
            Accessible.name: strings.t("addMore")
          }

          TextArea {
            id: field
            x: composer.expanded ? 0 : plusButton.x + plusButton.width
            y: composer.expanded ? tray.y + tray.height : Math.round((composer.height - height) / 2)
            width: (composer.expanded ? composer.width : sendButton.x) - x
            height: implicitHeight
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
            leftPadding: composer.expanded ? Style.space(14) : Style.space(6)
            rightPadding: Style.space(6)
            topPadding: Style.space(8)
            bottomPadding: Style.space(8)
            background: null
            onTextChanged: {
              if (root.phase === "landing") {
                if (text !== "") landed.restart()
              } else if (root.service) root.service.setDraft(text)
            }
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
              // The menu of what can be added takes the arrows, Enter and
              // Escape while it is open.
              if (root.addMenuOpen) {
                if (event.key === Qt.Key_Escape) {
                  root.addMenuOpen = false
                  event.accepted = true
                  return
                }
                if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                  root.addChoice = event.key === Qt.Key_Down ? (root.addChoice + 1) % 2
                    : root.addChoice <= 0 ? 1 : root.addChoice - 1
                  event.accepted = true
                  return
                }
                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && root.addChoice >= 0) {
                  root.chooseAdd(root.addChoice)
                  event.accepted = true
                  return
                }
              }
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
            // Offline, or while files are still going in, it stays off
            // otherwise.
            readonly property bool ready: root.phase === "recording"
              || (root.phase === "" && (/\S/.test(field.text) || root.attachments.length > 0)
                && !(root.service && (root.service.offline || root.service.uploading)))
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

    // Over the message box, as chatgpt.com opens it from its "+": what can
    // be added to the message.
    Rectangle {
      id: addMenu
      z: 3
      visible: root.addMenuOpen
      x: column.x
      y: column.y + talk.y + composer.y - height - Style.space(6)
      width: column.width
      height: addColumn.implicitHeight + Style.space(6) * 2
      radius: Style.space(16)
      color: Util.mix(Commons.Color.popups.background, Commons.Color.popups.text, 0.14)
      border.width: 1
      border.color: Util.alpha(Commons.Color.popups.text, 0.15)

      Column {
        id: addColumn
        x: Style.space(6)
        y: Style.space(6)
        width: parent.width - x * 2
        Repeater {
          model: [{icon: root.icons.paperclip, label: strings.t("addFiles")},
            {icon: root.icons.camera, label: strings.t("screenshot")}]
          Rectangle {
            id: addRow
            required property var modelData
            required property int index
            width: addColumn.width
            height: Style.space(32)
            radius: Style.space(10)
            color: root.addChoice === index ? Util.alpha(Commons.Color.popups.text, 0.1) : "transparent"
            Row {
              x: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(10)
              Glyph {
                anchors.verticalCenter: parent.verticalCenter
                size: Style.space(16)
                tint: Commons.Color.popups.text
                path: addRow.modelData.icon
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: addRow.modelData.label
                color: Commons.Color.popups.text
                font.family: Qt.application.font.family
                font.pixelSize: Style.font.body
              }
            }
            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.addChoice = addRow.index
              onClicked: root.chooseAdd(addRow.index)
            }
          }
        }
      }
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
