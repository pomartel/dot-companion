import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import "Markup.js" as Markup
import "Model.js" as Model

// The Dot's conversation, shared by the widget on every bar. It is read when
// a panel opens, and every few seconds for five minutes after a send from
// here, so the reply shows up by itself. An open panel reads it every few
// seconds too. Nothing runs otherwise: a message sent from the web or a phone
// is there the next time the panel opens.
Item {
  id: root

  property var shell: null
  property var messages: []
  property bool loaded: false
  property bool failed: false
  // Codex holds no ChatGPT session to borrow, or one ChatGPT refuses.
  property bool signedOut: false
  property bool codexInstalled: true
  onSignedOutChanged: if (signedOut) codexCheck.running = true
  property string room: ""
  property string member: ""
  property string lastId: ""
  // The Dot's own name and the file of its avatar, once known.
  property string name: ""
  property string avatar: ""
  // Counts the avatar's downloads, since its file keeps one path.
  property int avatarVersion: 0
  // The sheet of frames that animates a Dot whose avatar is a Codex pet.
  property string pet: ""
  // Whether the Dot is paused and when it last checked in, in milliseconds;
  // read with its name, and again now and then.
  property bool paused: false
  property double seen: 0
  property double profileAt: 0
  // A message went out from here and the Dot has not answered it yet.
  property bool awaitingReply: false
  // The Dot answered a message sent from here.
  signal replied()
  property bool watching: false
  property double pausedUntil: 0
  // Older messages are read a page at a time as the conversation is scrolled
  // up, until its first message is reached.
  property bool reachedStart: false
  readonly property bool loadingOlder: older.running
  // The dictation Omarchy is set up to use. Hex has typed what it heard by
  // the time its stop command returns; the others transcribe after theirs.
  readonly property string dictationBackend: backendFile.text().trim().split("\n")[0]
  readonly property bool dictationTypesBeforeReturning: dictationBackend === "hex"
  // No dictation is chosen in Omarchy: the plugin offers none.
  readonly property bool dictationAvailable: dictationBackend !== ""
  property double sentAt: 0
  property var widgets: []
  readonly property string script: decodeURIComponent(Qt.resolvedUrl("dot.sh").toString().replace(/^file:\/\//, ""))
  readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/pomartel.dot-companion"

  function registerWidget(widget) { if (widgets.indexOf(widget) < 0) widgets = widgets.concat([widget]) }
  function unregisterWidget(widget) { widgets = widgets.filter(function(w) { return w !== widget }) }

  // The widget on the focused monitor's bar.
  function focusedWidget() {
    var name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
    return widgets.filter(function(w) { return w.QsWindow.window && w.QsWindow.window.screen.name === name })[0]
      || widgets[0] || null
  }

  // Runs `omarchy-dictation start` or `stop`, with whichever dictation Omarchy
  // is set up to use. `done` gets "" or what went wrong.
  function dictation(action, done) {
    var process = action === "start" ? starter : stopper
    if (process.running) { if (done) done(""); return }
    process.done = done
    process.running = true
  }

  // Messages on their way: shown at once, faded, until the conversation read
  // again holds them.
  property var pending: []
  property int pendingSeed: 0

  // Sends `text` to the Dot. `done` gets "" or what went wrong.
  function send(text, done) {
    if (sender.running) { if (done) done("busy"); return }
    var item = {id: "pending" + (++pendingSeed), dot: false, at: new Date().toISOString(),
      text: String(text).trim().slice(0, 8000), files: [], sig: "", pending: true}
    pending = pending.concat([item])
    messages = messages.concat([item])
    sender.item = item
    sender.done = done
    sender.input = String(text)
    // The room was checked when the conversation was read: one request sends.
    sender.command = room ? [script, "send", "--room", room, "-"] : [script, "send", "-"]
    sender.running = true
  }

  function problem(code, text) {
    if (code === 0) return ""
    return String(text || "").trim().slice(0, 300) || "exit " + code
  }

  // A read that failed, a refused one among them, holds the automatic reads
  // back for a minute, so they do not pile onto a service that is saying no.
  // `now` reads anyway, for someone opening the panel.
  function refresh(now) {
    if (fetch.running) return
    if (!now && Date.now() < pausedUntil) return
    // Who the Dot is and how it is doing takes two more requests: asked for
    // again by someone opening the panel, and every five minutes it is read.
    var known = room && Date.now() - profileAt < (now ? 30000 : 300000)
    fetch.command = known ? [script, "messages", room, member] : [script, "messages"]
    fetch.running = true
  }

  function sent() {
    sentAt = Date.now()
    awaitingReply = true
    patience.restart()
    // Nothing is read in the background for a reply nobody is shown.
    watching = widgets.some(function(w) { return w.replyNotifications !== "off" || w.panelOpen })
    poll.interval = 2000
    poll.restart()
    refresh()
  }

  function toggleCard() {
    var widget = focusedWidget()
    if (widget) widget.toggleCard()
  }

  function openLink(href) {
    var url = Markup.link(href)
    if (url) Qt.openUrlExternally(url)
  }

  // An image the script downloaded, in whatever shows images.
  function openFile(path) {
    if (/^\/[^\s?#%]*\/pomartel\.dot-companion\/files\/[a-zA-Z0-9_~-]+$/.test(String(path)))
      Quickshell.execDetached(["xdg-open", String(path)])
  }

  // Opens the Dot's conversation: in the ChatGPT desktop app when it is
  // running, which takes it as a codex://dots link; in the browser otherwise.
  function openDot() {
    Quickshell.execDetached(["sh", "-c",
      'if pgrep -x ChatGPT >/dev/null 2>&1 && command -v chatgpt >/dev/null 2>&1; then exec chatgpt codex://dots; fi; '
      + 'exec xdg-open https://chatgpt.com/dots'])
  }

  // Signs Codex in to ChatGPT in a terminal, or shows where to get Codex.
  function signIn() {
    Quickshell.execDetached(["sh", "-c",
      'if ! command -v codex >/dev/null 2>&1; then exec xdg-open https://developers.openai.com/codex/cli; fi; '
      + 'if command -v omarchy-launch-floating-terminal-with-presentation >/dev/null 2>&1; then '
      + 'exec omarchy-launch-floating-terminal-with-presentation codex login; fi; '
      + 'exec xdg-terminal-exec -e codex login'])
  }

  // A desktop notification of what the Dot said, as plain text, that stays
  // `seconds`: for good at 0.
  function notify(text, seconds) {
    var body = String(text || "").trim().slice(0, 300).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    var ms = Math.max(0, Math.round(seconds)) * 1000
    // The shell's notifications take 0 as their usual few seconds: one meant
    // to stay is marked sticky.
    Quickshell.execDetached(["notify-send", "--app-name", "Dot Companion", "--expire-time", String(ms)]
      .concat(ms === 0 ? ["--hint", "boolean:omarchy-sticky:true"] : [])
      .concat(avatar ? ["--icon", avatar] : []).concat(["--", name || "Dot", body]))
  }

  function loadOlder() {
    if (older.running || reachedStart || !room || messages.length === 0) return
    if (Date.now() < pausedUntil) return
    older.command = [script, "messages", room, member, messages[0].id]
    older.running = true
  }

  function applyOlder(code, text) {
    var data = code === 0 ? Model.parse(text) : null
    if (!data) { pausedUntil = Date.now() + 60000; return }
    var merged = Model.merge(messages, data.items, 600)
    // Nothing new: the first message is in, or no more are kept.
    if (merged === messages || merged[0].id === messages[0].id) reachedStart = true
    else messages = merged
  }

  function apply(code, text) {
    var data = code === 0 ? Model.parse(text) : null
    failed = !data
    signedOut = code === 3
    // Signed out, the panel keeps looking, to open up once the sign-in is done.
    pausedUntil = data ? 0 : Date.now() + (signedOut ? 4000 : 60000)
    if (!data) {
      // Look the conversation up again next time, in case it changed.
      room = ""
      member = ""
      return
    }
    room = data.room
    member = data.member
    if (data.name) name = data.name
    if (data.avatar) {
      avatar = data.avatar
      avatarVersion++
    }
    if (data.pet) pet = data.pet
    if (data.presence) {
      paused = data.presence.paused
      seen = data.presence.seen
      profileAt = Date.now()
    }
    // Only the reply to a message sent from here announces itself.
    var count = watching || awaitingReply ? Model.fresh(data.items, lastId, true) : 0
    if (data.items.length) lastId = data.items[data.items.length - 1].id
    // An unchanged conversation is left alone, and so is what draws it.
    // What was kept from last time gives way to what is read now, so nothing
    // missed or deleted since lingers.
    var held = pending.length > 0
    var read = held ? messages.filter(function(m) { return !m.pending }) : messages
    var merged = restored ? data.items : Model.merge(read, data.items, 600)
    restored = false
    // A message on its way is in once the conversation holds the user's own
    // with its text.
    if (held) {
      pending = pending.filter(function(m) {
        if (sender.item === m) return true
        var since = Date.parse(m.at) - 120000
        return !data.items.some(function(said) {
          return !said.dot && said.text.trim() === m.text && Date.parse(String(said.at).replace(/(\.\d{3})\d+/, "$1")) >= since
        })
      })
    }
    if (held || merged !== messages) {
      messages = pending.length ? merged.concat(pending) : merged
      keep()
    }
    loaded = true
    if (count <= 0) return
    var shown = widgets.some(function(w) { return w.panelOpen })
    var widget = focusedWidget()
    var said = data.items.filter(function(item) { return item.dot })
    if (!shown && watching && widget) widget.showReply(said.length ? said[said.length - 1].text : "")
    awaitingReply = false
    replied()
  }

  // The last messages are kept on disk, for the panel to show them at once
  // the next time the shell starts, while they are read again.
  function keep() {
    if (!room || !member) return
    store.setText(JSON.stringify({room: room, member: member, name: name, avatar: avatar, pet: pet,
      presence: {paused: paused}, items: messages.filter(function(m) { return !m.pending }).slice(-32)}) + "\n")
  }

  property bool restored: false

  function restore() {
    if (messages.length) return
    var data = Model.parse(store.text())
    if (!data || !data.items.length) return
    if (data.name) name = data.name
    if (data.avatar) avatar = data.avatar
    if (data.pet) pet = data.pet
    paused = data.presence !== null && data.presence.paused
    messages = data.items
    lastId = data.items[data.items.length - 1].id
    restored = true
  }

  // Only its owner reads what the Dot said.
  Process {
    running: true
    command: ["sh", "-c", 'mkdir -p "$1" && chmod 700 "$1"', "sh", root.cacheDir]
    onExited: root.restore()
  }

  FileView {
    id: store
    path: root.cacheDir + "/conversation.json"
    blockLoading: true
    atomicWrites: true
    printErrors: false
  }

  // The Dot is not waited on for ever.
  Timer { id: patience; interval: 300000; onTriggered: root.awaitingReply = false }

  FileView {
    id: backendFile
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/defaults/dictation"
    watchChanges: true
    onFileChanged: reload()
    blockLoading: true
    printErrors: false
  }

  Process {
    id: starter
    property var done: null
    command: ["omarchy-dictation", "start"]
    stdout: StdioCollector {}
    stderr: StdioCollector { id: startError }
    onExited: function(code) { if (done) done(root.problem(code, startError.text)) }
  }

  Process {
    id: stopper
    property var done: null
    command: ["omarchy-dictation", "stop"]
    stdout: StdioCollector {}
    stderr: StdioCollector { id: stopError }
    onExited: function(code) { if (done) done(root.problem(code, stopError.text)) }
  }

  Process {
    id: sender
    property var done: null
    property var item: null
    property string input: ""
    stdinEnabled: true
    onStarted: { write(input); input = ""; stdinEnabled = false }
    stdout: StdioCollector {}
    stderr: StdioCollector { id: sendError }
    onExited: function(code) {
      stdinEnabled = true
      // What did not go out leaves the conversation.
      if (code !== 0 && item) {
        var gone = item
        root.pending = root.pending.filter(function(m) { return m !== gone })
        root.messages = root.messages.filter(function(m) { return m !== gone })
      }
      item = null
      if (code === 0) root.sent()
      if (code === 3) root.signedOut = true
      if (done) done(root.problem(code, sendError.text))
    }
  }

  Process {
    id: codexCheck
    command: ["sh", "-c", "command -v codex"]
    stdout: StdioCollector {}
    onExited: function(code) { root.codexInstalled = code === 0 }
  }

  Process {
    id: older
    stdout: StdioCollector { id: olderOutput }
    stderr: StdioCollector {}
    onExited: function(code) { root.applyOlder(code, olderOutput.text) }
  }

  Process {
    id: fetch
    stdout: StdioCollector { id: output }
    stderr: StdioCollector {}
    onExited: function(code) { root.apply(code, output.text) }
  }

  // The Dot answers within the minute after a send: poll faster until then.
  Timer {
    id: poll
    interval: 2000
    repeat: true
    running: root.watching
    onTriggered: {
      var since = Date.now() - root.sentAt
      if (since >= 300000) { root.watching = false; return }
      interval = since < 60000 ? 2000 : 5000
      root.refresh()
    }
  }

  ShellIpc {
    target: "pomartel.dot-companion"
    function sent(): void { root.sent() }
    function refresh(): void { root.refresh() }
    function toggle(): void { root.toggleCard() }
    function open(): void { var w = root.focusedWidget(); if (w) w.open() }
    function close(): void { root.widgets.forEach(function(w) { w.close() }) }
    function dictate(): void { var w = root.focusedWidget(); if (w) w.dictate() }
    function cancel(): void { var w = root.focusedWidget(); if (w) w.cancelDictation() }
  }
}
