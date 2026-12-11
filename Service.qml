import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import "Markup.js" as Markup
import "Model.js" as Model

// The Dot's conversation, shared by the widget on every bar. It is read when
// a panel opens, then every five seconds while one is open. After a send,
// it checks every two seconds for the first reply and every five seconds
// for follow-ups, within three minutes of the send. With the panel closed,
// a widget set to notify of every message reads it every minute otherwise.
// Nothing runs otherwise: a message sent from the web or a phone is there the
// next time the panel opens.
Item {
  id: root

  property var shell: null
  property var messages: []
  property bool loaded: false
  property bool failed: false
  // Without a network: what was read stays, and reads start again, sooner
  // than after another failure, once the network changes or comes back.
  property bool offline: false
  property int offlineDelay: 0
  // Codex holds no ChatGPT session to borrow, or one ChatGPT refuses.
  property bool signedOut: false
  property bool codexInstalled: true
  onSignedOutChanged: if (signedOut) codexCheck.running = true
  property string account: ""
  property string authPath: ""
  property int generation: 0
  signal conversationCleared()
  property string room: ""
  property string member: ""
  property string lastId: ""
  // The Dot's own name and the file of its avatar, once known.
  property string name: ""
  property string avatar: ""
  // Only changed bytes need a new image URL.
  property int avatarVersion: 0
  // The sheet of frames that animates a Dot whose avatar is a Codex pet.
  property string pet: ""
  // Whether the Dot is paused and when it last checked in, in milliseconds;
  // read with its name, and again now and then.
  property bool paused: false
  property double seen: 0
  property double profileAt: 0
  // A message went out from here and the Dot has not replied yet.
  property bool awaitingReply: false
  // The Dot answered a message sent from here.
  signal replied()
  readonly property bool panelOpen: widgets.some(function(w) { return w.panelOpen })
  readonly property bool watching: patience.running && (panelOpen || widgets.some(function(w) {
    return w.notifications !== "off"
  }))
  // A widget shows every new message from the Dot, its replies or not.
  readonly property bool alwaysWatching: widgets.some(function(w) { return w.notifications === "always" })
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
  property var widgets: []
  readonly property string script: decodeURIComponent(Qt.resolvedUrl("dot.sh").toString().replace(/^file:\/\//, ""))
  readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/pomartel.dot-companion"
  readonly property string draftPath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/pomartel.dot-companion/draft.json"
  property string draft: ""

  function setDraft(text) {
    if (!account || text === draft) return
    draft = text
    draftSave.restart()
  }

  // What waits for the typing to pause goes to disk now: before a send, a
  // close or the shell going away.
  function flushDraft() { if (draftSave.running) keepDraft() }

  function keepDraft() {
    draftSave.stop()
    if (!account || !room || !member) return
    // The composer clears at once, but a restart before the send's receipt
    // should leave the text available for review.
    var text = draft
    if (!/\S/.test(text) && sender.generation === generation) text = sender.draftText
    var saved = /\S/.test(text) ? JSON.stringify({account: account, room: room, member: member, text: text}) + "\n" : ""
    if (draftStore.text() !== saved) draftStore.setText(saved)
  }

  function restoreDraft() {
    // A session read that fails for a moment says nothing about the draft:
    // signing out and switching accounts clear it on their own.
    if (!account) return
    var raw = draftStore.text()
    if (raw) {
      var saved = null
      try { saved = JSON.parse(raw) } catch (_) {}
      if (!saved || saved.account !== account || typeof saved.text !== "string"
          || !Model.ID.test(saved.room || "") || !Model.ID.test(saved.member || "")) {
        draftStore.setText("")
      } else if (room && saved.room === room && saved.member === member && !draft) {
        draft = saved.text
      }
    }
    keepDraft()
  }

  function registerWidget(widget) { if (widgets.indexOf(widget) < 0) widgets = widgets.concat([widget]) }
  function unregisterWidget(widget) {
    widgets = widgets.filter(function(w) { return w !== widget })
    if (dictationOwner === widget) {
      starter.done = null
      stopper.done = null
      stopDictation(null)
      dictationOwner = null
    }
  }

  // The widget on the focused monitor's bar.
  function focusedWidget() {
    var name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
    return widgets.filter(function(w) { return w.QsWindow.window && w.QsWindow.window.screen.name === name })[0]
      || widgets[0] || null
  }

  // Only the first press follows focus. Keep the same bar through
  // release, cancellation and delivery, even if the pointer changes screens.
  property var dictationOwner: null
  property bool stopRequested: false

  function beginDictation(widget, done) {
    if (!account || signedOut || dictationOwner || starter.running || stopper.running) return false
    dictationOwner = widget
    stopRequested = false
    starter.done = done
    starter.running = true
    return true
  }

  function stopDictation(done) {
    if (!dictationOwner || stopRequested) return
    stopRequested = true
    stopper.done = done
    // A quick release or a disappearing bar can beat the start command.
    if (!starter.running) stopper.running = true
  }

  // The user's reactions on their way, by message: the emoji, or "" for one
  // taken back. They show at once, and stay over what a read brings until
  // ChatGPT has them.
  property var reacting: ({})
  property var reactionQueue: []

  function react(mid, emoji) {
    if (!room || !Model.ID.test(String(mid)) || (emoji && Model.REACTIONS.indexOf(emoji) < 0)) return
    var next = Object.assign({}, reacting)
    next[mid] = emoji
    reacting = next
    messages = withReacting(messages)
    reactionQueue = reactionQueue.filter(function(r) { return r.mid !== mid }).concat([{mid: mid, emoji: emoji}])
    nextReaction()
  }

  function nextReaction() {
    if (reactor.running || !reactionQueue.length) return
    var job = reactionQueue[0]
    reactionQueue = reactionQueue.slice(1)
    reactor.mid = job.mid
    reactor.emoji = job.emoji
    reactor.generation = generation
    reactor.command = job.emoji ? [script, "react", room, job.mid, job.emoji] : [script, "unreact", room, job.mid]
    reactor.running = true
  }

  // `list` with the reactions on their way in place of those read.
  function withReacting(list) {
    if (!Object.keys(reacting).length) return list
    var changed = false
    var out = list.map(function(m) {
      if (!(m.id in reacting)) return m
      var mine = Model.withMine(m.reactions, reacting[m.id])
      var rsig = Model.reactionSig(mine)
      if (rsig === (m.rsig || "")) return m
      changed = true
      return Object.assign({}, m, {reactions: mine, rsig: rsig})
    })
    return changed ? out : list
  }

  // Messages on their way: shown at once, faded, until the conversation read
  // again holds them.
  property var pending: []
  // The last messages sent from here, by id: any other of the user's is
  // written elsewhere.
  property var sentIds: []
  function remember(id) { if (sentIds.indexOf(id) < 0) sentIds = sentIds.slice(-19).concat([id]) }

  // Whether the user wrote elsewhere, the web or a phone, after the message
  // `after` and before the Dot said anything.
  function wroteElsewhere(items, after) {
    var i = items.length - 1
    while (i >= 0 && items[i].id !== after) i--
    if (i < 0) return false
    for (i++; i < items.length; i++) {
      if (items[i].dot) return false
      if (sentIds.indexOf(items[i].id) < 0) return true
    }
    return false
  }
  property int pendingSeed: 0

  // Files for the next message, as chatgpt.com takes them: each goes into
  // the conversation as soon as it is added, and the message names them.
  // {key, path, name, image, shot, state: "uploading", "failed" or "ready", fileId}
  property var attachments: []
  property int attachmentSeed: 0
  readonly property int attachmentLimit: 10
  readonly property bool uploading: attachments.some(function(a) { return a.state === "uploading" })
  readonly property bool uploadFailed: attachments.some(function(a) { return a.state === "failed" })
  // A file could not go in: the widget says why.
  signal attachmentFailed(string problem)
  // Screenshots wait here for the message that carries them.
  readonly property string shotDir: cacheDir + "/outgoing"

  // Adds the files at `paths`, `shot` when the plugin took them itself.
  function attach(paths, shot) {
    if (!account || signedOut) return
    var added = []
    for (var i = 0; i < paths.length && attachments.length + added.length < attachmentLimit; i++) {
      var path = String(paths[i])
      if (!/^\//.test(path) || /[\u0000-\u001f]/.test(path)) continue
      var item = {key: "a" + (++attachmentSeed), path: path, name: path.slice(path.lastIndexOf("/") + 1).slice(0, 200),
        image: /\.(png|jpe?g|webp|gif)$/i.test(path), shot: shot === true, state: "uploading", fileId: ""}
      added.push(item)
      upload(item)
    }
    if (paths.length > added.length && attachments.length + added.length >= attachmentLimit)
      attachmentFailed("A message carries up to " + attachmentLimit + " files.")
    attachments = attachments.concat(added)
  }

  function upload(item) {
    var job = uploadJob.createObject(root, {key: item.key, generation: generation,
      command: room ? [script, "upload", "--room", room, item.path] : [script, "upload", item.path]})
    job.running = true
  }

  // Only the user may retry a refused file. Never silently leave it out
  // of a message or upload it again on sign-in.
  function retryUpload(key) {
    if (!account || signedOut || offline) return
    var index = attachments.findIndex(function(a) { return a.key === key && a.state === "failed" })
    if (index < 0) return
    var next = attachments.slice()
    next[index] = Object.assign({}, next[index], {state: "uploading"})
    attachments = next
    upload(next[index])
  }

  // Takes a file back out of the next message.
  function detach(key) {
    var gone = attachments.filter(function(a) { return a.key === key })
    attachments = attachments.filter(function(a) { return a.key !== key })
    gone.forEach(dropShot)
  }

  // A screenshot no message will carry is deleted.
  function dropShot(a) {
    if (a.shot && String(a.path).startsWith(shotDir + "/")) Quickshell.execDetached(["rm", "-f", "--", a.path])
  }

  function uploaded(key, jobGeneration, code, text, error) {
    if (jobGeneration !== generation) return
    var index = attachments.findIndex(function(a) { return a.key === key })
    if (index < 0) return
    var reply = null
    if (code === 0) {
      try { reply = JSON.parse(text) } catch (_) {}
      if (!reply || !Model.ID.test(reply.id || "") || (room && reply.room !== room)) code = 1
    }
    if (code === 4) { apply(code, ""); return }
    if (code !== 0 && code !== 3) {
      if (code === 5) wentOffline()
      detach(key)
      attachmentFailed(code === 5 ? "offline" : problem(code, error))
      return
    }
    var next = attachments.slice()
    next[index] = Object.assign({}, next[index], code === 3 ? {state: "failed"} : {state: "ready", fileId: reply.id})
    attachments = next
    if (code === 3) apply(code, "")
  }

  // The desktop's file chooser, for files to add. `done` gets their paths.
  function pickFiles(title, done) {
    if (picker.running || !account || signedOut) return false
    picker.generation = generation
    picker.done = done
    picker.command = ["omarchy-file-select", "--title", String(title), "--multiple"]
    picker.running = true
    return true
  }

  // A screenshot as Omarchy takes them: a region, a window or the screen.
  // `done` gets the path of the picture, or "" when none was taken.
  function screenshot(started, done) {
    if (started !== generation || shooter.running || !account || signedOut) return false
    shooter.generation = started
    shooter.done = done
    shooter.running = true
    return true
  }

  // Sends `text` to the Dot, with the files added for it unless `bare`.
  // `done` gets "" or what went wrong.
  function send(text, done, bare) {
    if (!account || signedOut) { if (done) done("Sign in to ChatGPT with Codex."); return }
    if (sender.running || uploading || (!bare && uploadFailed)) { if (done) done("busy"); return }
    var carried = bare ? [] : attachments.filter(function(a) { return a.state === "ready" })
    // Shown at once from where they are, until the conversation has them.
    var files = carried.map(function(a) {
      return a.image ? {kind: "image", id: "local-" + a.key, name: a.name, path: a.path, w: 0, h: 0}
        : {kind: "file", id: "local-" + a.key, name: a.name}
    })
    var item = {id: "pending:" + (++pendingSeed), dot: false, at: new Date().toISOString(),
      text: String(text).trim().slice(0, 8000), files: files, sig: files.length ? JSON.stringify(files) : "", pending: true}
    pending = pending.concat([item])
    messages = messages.concat([item])
    if (!bare) attachments = []
    sender.generation = generation
    sender.draftText = bare ? "" : String(text)
    keepDraft()
    sender.item = item
    sender.carried = carried
    sender.done = done
    sender.input = String(text)
    var command = [script, "send-receipt"]
    // The room was checked when the conversation was read: one request sends.
    if (room) command.push("--room", room)
    carried.forEach(function(a) { command.push("--attach", a.fileId) })
    command.push("-")
    sender.command = command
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
    if (!account) {
      if (now || panelOpen) checkContext(true)
      return
    }
    if (fetch.running) { if (now) fetch.again = true; return }
    if (!now && Date.now() < pausedUntil) return
    // Who the Dot is and how it is doing takes two more requests: asked for
    // again by someone opening the panel, and every five minutes it is read.
    var known = room && Date.now() - profileAt < (now ? 30000 : 300000)
    fetch.generation = generation
    fetch.command = known ? [script, "page", room, member] : [script, "page"]
    fetch.running = true
  }

  function sent() {
    awaitingReply = true
    patience.restart()
    if (watching) refresh()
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
    var directory = cacheDir + "/rooms/" + room + "/files/"
    if (room && String(path).startsWith(directory) && Model.ID.test(String(path).slice(directory.length)))
      Quickshell.execDetached(["xdg-open", String(path)])
  }

  // A file sent in the conversation, fetched from ChatGPT as chatgpt.com does
  // when it is opened there, then opened in whatever opens its kind. A second
  // click while it comes waits for it.
  property var fetchingFiles: ({})
  function openSent(fileId) {
    fileId = String(fileId || "")
    if (!room || !account || signedOut || !Model.ID.test(fileId) || fetchingFiles[fileId]) return
    var fetching = Object.assign({}, fetchingFiles)
    fetching[fileId] = true
    fetchingFiles = fetching
    fileJob.createObject(root, {fileId: fileId, generation: generation, command: [script, "file", room, fileId]}).running = true
  }

  function fetchedFile(fileId, jobGeneration, code, output, error) {
    if (jobGeneration !== generation) return
    var fetching = Object.assign({}, fetchingFiles)
    delete fetching[fileId]
    fetchingFiles = fetching
    if (!account || signedOut) return
    var path = String(output).trim()
    var directory = cacheDir + "/rooms/" + room + "/downloads/" + fileId + "/"
    if (code === 0 && path.startsWith(directory) && path.indexOf("/", directory.length) < 0 && path.length > directory.length)
      Quickshell.execDetached(["xdg-open", path])
    else
      attachmentFailed(code === 5 ? "offline" : problem(code || 1, error))
  }

  // Opens the Dot's conversation: in the ChatGPT desktop app when it is
  // running, which takes it as a codex://dots link; in the browser otherwise.
  function openDot() {
    Quickshell.execDetached(["sh", "-c",
      'if pgrep -x ChatGPT >/dev/null 2>&1 && command -v chatgpt >/dev/null 2>&1; then exec chatgpt codex://dots; fi; '
      + 'exec xdg-open https://chatgpt.com/dots'])
  }

  // Signs Codex in to ChatGPT in a terminal. Without Codex, installs it as
  // Omarchy's menu does, or shows where to get it outside Omarchy.
  function signIn() {
    Quickshell.execDetached(["sh", "-c",
      'if ! command -v codex >/dev/null 2>&1; then '
      + 'if command -v omarchy-install-ai-cli >/dev/null 2>&1 && command -v omarchy-launch-floating-terminal-with-presentation >/dev/null 2>&1; then '
      + 'exec omarchy-launch-floating-terminal-with-presentation "omarchy-install-ai-cli codex"; fi; '
      + 'exec xdg-open https://developers.openai.com/codex/cli; fi; '
      + 'if command -v omarchy-launch-floating-terminal-with-presentation >/dev/null 2>&1; then '
      + 'exec omarchy-launch-floating-terminal-with-presentation codex login; fi; '
      + 'exec xdg-terminal-exec -e codex login'])
  }

  // A desktop notification of what the Dot said, that stays `seconds`: for
  // good at 0. Its Markdown is drawn as in the panel, in the few tags the
  // shell's notifications take (bold, italics, strikethrough, links, line
  // breaks); every other character is escaped.
  function notify(text, seconds) {
    var body = Markup.render(String(text || "").trim().slice(0, 300))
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
    if (messages[0].pending) return
    older.generation = generation
    older.command = [script, "page", room, member, messages[0].id]
    older.running = true
  }

  function wentOffline() {
    offline = true
    offlineDelay = Math.min(60000, Math.max(5000, offlineDelay * 2))
    pausedUntil = Date.now() + offlineDelay
  }

  property alias media: mediaQueue
  MediaQueue { id: mediaQueue; service: root }

  // Only the first line is the conversation. Download jobs stay in memory.
  function readPage(text) {
    var end = text.indexOf("\n")
    var data = Model.parse(end < 0 ? text : text.slice(0, end))
    if (data) data.media = end < 0 ? [] : text.slice(end + 1).trim().split("\n").filter(Boolean)
    return data
  }

  function applyOlder(code, text) {
    var data = code === 0 ? readPage(text) : null
    if (code === 3 || code === 4) { apply(code, ""); return }
    if (code === 5) { wentOffline(); return }
    if (!data) { pausedUntil = Date.now() + 60000; return }
    if (data.room !== room || data.member !== member || !messages.length) return
    var history = pending.length ? messages.filter(function(m) { return !m.pending }) : messages
    var merged = Model.merge(history, data.items, 600)
    reachedStart = merged === history || !merged.length || merged[0].id === messages[0].id
    mediaQueue.update(data, merged, merged !== history)
    if (merged !== history) messages = merged.concat(pending)
  }

  function apply(code, text) {
    var data = code === 0 ? readPage(text) : null
    if (code === 4) { clearConversation(); account = ""; checkContext(true); return }
    if (code === 5) { wentOffline(); return }
    offline = false
    offlineDelay = 0
    failed = !data
    // A refused session, or a renewal that could not reach OpenAI, keeps the
    // conversation: only a different account (code 4 or a new fingerprint)
    // clears it.
    if (code === 3) signedOut = true
    pausedUntil = data ? 0 : Date.now() + (signedOut ? 4000 : 60000)
    if (!data) { profileAt = 0; return }
    if (!account) return
    if (room && (data.room !== room || data.member !== member)) clearConversation()
    var firstRead = !room
    signedOut = false
    room = data.room
    member = data.member
    if (firstRead) restoreDraft()
    if (data.presence) {
      name = data.name
      avatar = data.avatar
      pet = data.pet
      paused = data.presence.paused
      seen = data.presence.seen
      profileAt = Date.now()
    }
    // The reply to a message sent from here announces itself, and anything
    // new for a widget that shows every message.
    var prompted = watching || awaitingReply
    var count = prompted ? Model.fresh(data.items, lastId, true)
      : alwaysWatching ? Model.fresh(data.items, lastId, false) : 0
    var previous = lastId
    lastId = data.items.length ? data.items[data.items.length - 1].id : ""
    // An unchanged conversation is left alone, and so is what draws it.
    // What was kept from last time gives way to what is read now, so nothing
    // missed or deleted since lingers.
    var held = pending.length > 0
    var read = held ? messages.filter(function(m) { return !m.pending }) : messages
    var merged = restored ? data.items : Model.latest(read, data, 600)
    restored = false
    if (held) {
      var ids = new Set(merged.map(function(m) { return m.id }))
      // A read can land before the send's receipt names the message. The
      // in-flight bubble then gives way to the first new message of the
      // user's with its text, so the two are never shown together. Messages
      // already shown, or claimed by an earlier send, are not it.
      var known = new Set(read.map(function(m) { return m.id }))
      var claimed = new Set()
      pending.forEach(function(m) { if (m.serverId) claimed.add(m.serverId) })
      pending = pending.filter(function(m) {
        if (m.serverId) return !ids.has(m.serverId)
        var since = Date.parse(m.at) - 120000
        var match = merged.find(function(said) {
          return !said.dot && !known.has(said.id) && !claimed.has(said.id) && said.text.trim() === m.text
            && Date.parse(String(said.at).replace(/(\.\d{3})\d+/, "$1")) >= since
        })
        if (!match) return true
        m.serverId = match.id
        root.remember(match.id)
        claimed.add(match.id)
        return false
      })
    }
    merged = withReacting(merged)
    var changed = held || merged !== messages
    mediaQueue.update(data, merged, changed)
    if (changed) messages = pending.length ? merged.concat(pending) : merged
    if (changed || data.presence || !loaded) keep()
    loaded = true
    // Set to replies, a message written elsewhere before the Dot answers ends
    // the wait: what the Dot says next answers that one. A message still on
    // its way, not yet named, could be taken for it.
    if (awaitingReply && !alwaysWatching && !pending.some(function(m) { return !m.serverId })
        && wroteElsewhere(data.items, previous)) {
      awaitingReply = false
      patience.stop()
      return
    }
    if (count <= 0) return
    var widget = focusedWidget()
    var said = data.items.filter(function(item) { return item.dot })
    if (!panelOpen && (watching || alwaysWatching) && widget)
      widget.showReply(said.length ? said[said.length - 1].text : "", prompted)
    awaitingReply = false
    replied()
  }

  // The last messages are kept on disk, for the panel to show them at once
  // the next time the shell starts, while they are read again.
  function keep() {
    if (!room || !member) return
    store.setText(JSON.stringify({account: account, room: room, member: member, name: name, avatar: avatar, pet: pet,
      presence: {paused: paused}, items: messages.filter(function(m) { return !m.pending }).slice(-32)}) + "\n")
  }

  property bool restored: false

  function clearConversation(preserveDraft) {
    if (preserveDraft) flushDraft()
    generation++
    room = ""
    member = ""
    lastId = ""
    name = ""
    avatar = ""
    pet = ""
    messages = []
    mediaQueue.clear()
    fetchingFiles = ({})
    pending = []
    reacting = ({})
    reactionQueue = []
    sentIds = []
    loaded = false
    restored = false
    reachedStart = false
    paused = false
    awaitingReply = false
    attachments.forEach(dropShot)
    attachments = []
    seen = 0
    profileAt = 0
    pausedUntil = 0
    patience.stop()
    store.setText("")
    draft = ""
    draftSave.stop()
    if (!preserveDraft) draftStore.setText("")
    conversationCleared()
  }

  function restore() {
    var raw = store.text()
    if (!raw) return
    var data = Model.parse(raw)
    if (!account || !data || data.account !== account) { store.setText(""); return }
    room = data.room
    member = data.member
    name = data.name
    avatar = data.avatar
    pet = data.pet
    paused = data.presence !== null && data.presence.paused
    messages = data.items
    lastId = messages.length ? messages[messages.length - 1].id : ""
    restored = true
  }

  // Only a local account fingerprint and the watched path reach QML: the
  // session files are watched, never read here.
  // Coalesce changes from atomic writes and account switches.
  function checkContext(refreshAfter) {
    if (refreshAfter) context.refreshAfter = true
    if (context.running) context.again = true
    else context.running = true
  }

  // A session file can be momentarily incomplete or unavailable. Invalidate
  // all older work and hide the conversation. Wait for a verified identity
  // and a fresh room before showing the saved text again.
  property bool sessionPending: false
  Timer {
    id: contextRetry
    interval: 1000
    onTriggered: {
      interval = Math.min(60000, interval * 2)
      root.checkContext(root.panelOpen || root.alwaysWatching)
    }
  }

  Process {
    id: context
    property bool again: false
    property bool refreshAfter: false
    property bool initialized: false
    command: [root.script, "context"]
    stdout: StdioCollector { id: contextOutput }
    Component.onCompleted: root.checkContext(false)
    onExited: function(code) {
      if (again) { again = false; running = true; return }
      var info = null
      try { info = JSON.parse(contextOutput.text) } catch (_) {}
      if (info && info.path) root.authPath = info.path
      if (code !== 0 || !info || typeof info.account !== "string") {
        if (!root.sessionPending) root.clearConversation(true)
        root.sessionPending = true
        root.account = ""
        root.signedOut = !!(info && info.missing)
        if (!contextRetry.running) contextRetry.start()
        return
      }
      contextRetry.stop()
      contextRetry.interval = 1000
      var next = info.account
      var changed = next !== root.account
      var recovering = root.sessionPending
      root.sessionPending = false
      if ((root.account && changed) || (!next && (recovering || !initialized))) root.clearConversation()
      root.account = next
      if (next && (!initialized || recovering)) {
        if (!recovering) root.restore()
        root.restoreDraft()
      }
      if (changed || !initialized || recovering) root.signedOut = !next
      initialized = true
      var wanted = refreshAfter || (changed && root.panelOpen)
      refreshAfter = false
      if (wanted && next) root.refresh(true)
    }
  }

  component SessionWatch: FileView {
    preload: false
    watchChanges: true
    printErrors: false
    onFileChanged: root.checkContext(root.watching || root.panelOpen)
  }
  SessionWatch { path: root.authPath }
  SessionWatch {
    path: Quickshell.env("CODEX_HOME") ? "" :
      (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/agents/accounts/codex.json"
  }

  // Omarchy's Do Not Disturb, as the shell keeps it on disk: a bar widget
  // from outside cannot reach the notification service itself.
  property string quietPath: Quickshell.env("HOME") + "/.local/state/omarchy/notifications/quiet.json"
  property bool doNotDisturb: false
  function readQuiet() {
    try { doNotDisturb = JSON.parse(quietFile.text() || "{}").dnd === true } catch (e) { doNotDisturb = false }
  }
  FileView {
    id: quietFile
    path: root.quietPath
    // Read at once, a change of path too: the file is a few bytes.
    blockAllReads: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    // Another path is read at once, not on a later turn.
    onPathChanged: root.readQuiet()
    onLoaded: root.readQuiet()
    onLoadFailed: root.doNotDisturb = false
  }

  FileView {
    id: store
    path: root.cacheDir + "/conversation.json"
    blockLoading: true
    atomicWrites: true
    blockWrites: true
    printErrors: false
  }

  FileView {
    id: draftStore
    path: root.draftPath
    preload: false
    blockAllReads: true
    atomicWrites: true
    blockWrites: true
    printErrors: false
  }

  // The draft is written once the typing pauses, not on every key.
  Timer { id: draftSave; interval: 500; onTriggered: root.keepDraft() }
  Component.onDestruction: flushDraft()

  // The first reply can be a reformulation. Keep watching until this window
  // ends, even after the first reply has cleared the thinking indicator.
  Timer { id: patience; interval: 180000; onTriggered: root.awaitingReply = false }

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
    onExited: function(code) {
      var complete = done
      done = null
      if (code !== 0) stopper.done = null
      else if (root.stopRequested) stopper.running = true
      if (complete) complete(root.problem(code, startError.text))
    }
  }

  Process {
    id: stopper
    property var done: null
    command: ["omarchy-dictation", "stop"]
    stdout: StdioCollector {}
    stderr: StdioCollector { id: stopError }
    onExited: function(code) {
      var complete = done
      done = null
      if (complete) complete(root.problem(code, stopError.text))
    }
  }

  Process {
    id: sender
    property int generation: 0
    environment: ({DOT_COMPANION_ACCOUNT: root.account})
    property var done: null
    property var item: null
    property var carried: []
    property string input: ""
    property string draftText: ""
    stdinEnabled: true
    onStarted: { write(input); input = ""; stdinEnabled = false }
    stdout: StdioCollector { id: receipt }
    stderr: StdioCollector { id: sendError }
    onExited: function(code) {
      stdinEnabled = true
      var sentItem = item
      var files = carried
      var complete = done
      done = null
      item = null
      carried = []
      draftText = ""
      if (generation !== root.generation || code === 4) {
        files.forEach(root.dropShot)
        if (generation === root.generation) root.apply(code, "")
        return
      }
      var ack = null
      if (code === 0) {
        try { ack = JSON.parse(receipt.text) } catch (_) {}
        if (!ack || !Model.ID.test(ack.id || "") || (root.room && root.room !== ack.room)) code = 1
      }
      // A refusal ends the operation too. Return recoverable files and
      // remove only this bubble before alerting the panel.
      if (code !== 0) root.attachments = files.concat(root.attachments).slice(0, root.attachmentLimit)
      if (code === 5) root.wentOffline()
      if (code === 0) { sentItem.serverId = ack.id; root.remember(ack.id) }
      if (code !== 0 || root.messages.some(function(m) { return m.id === sentItem.serverId })) {
        root.pending = root.pending.filter(function(m) { return m.id !== sentItem.id })
        root.messages = root.messages.filter(function(m) { return m.id !== sentItem.id })
      }
      if (code === 0) root.sent()
      if (complete) complete(root.problem(code, sendError.text), code)
      root.keepDraft()
      if (code === 3) root.apply(code, "")
    }
  }

  Process {
    id: reactor
    property int generation: 0
    property string mid: ""
    property string emoji: ""
    environment: ({DOT_COMPANION_ACCOUNT: root.account})
    stdout: StdioCollector {}
    stderr: StdioCollector { id: reactError }
    onExited: function(code) {
      if (generation === root.generation) {
        // Done or not, a read now shows what ChatGPT holds; a newer choice
        // for the same message still waits its turn.
        if (!root.reactionQueue.some(function(r) { return r.mid === mid })) {
          var next = Object.assign({}, root.reacting)
          delete next[mid]
          root.reacting = next
        }
        if (code === 5) root.wentOffline()
        else if (code !== 0) root.notify(root.problem(code, reactError.text), 6)
        root.refresh(true)
      }
      Qt.callLater(root.nextReaction)
    }
  }

  // Puts one file in the conversation, then goes.
  Component {
    id: uploadJob
    Process {
      id: job
      property string key: ""
      property int generation: 0
      environment: ({DOT_COMPANION_ACCOUNT: root.account})
      stdout: StdioCollector { id: uploadOutput }
      stderr: StdioCollector { id: uploadError }
      onExited: function(code) {
        root.uploaded(key, generation, code, uploadOutput.text, uploadError.text)
        job.destroy()
      }
    }
  }

  Component {
    id: fileJob
    Process {
      id: fetcher
      property string fileId: ""
      property int generation: 0
      environment: ({DOT_COMPANION_ACCOUNT: root.account})
      stdout: StdioCollector { id: fileOutput }
      stderr: StdioCollector { id: fileError }
      onExited: function(code) {
        root.fetchedFile(fileId, generation, code, fileOutput.text, fileError.text)
        fetcher.destroy()
      }
    }
  }

  Process {
    id: picker
    property int generation: 0
    property var done: null
    stdout: StdioCollector { id: picked }
    stderr: StdioCollector { id: pickError }
    onExited: function(code) {
      var complete = done
      done = null
      if (generation !== root.generation) return
      var paths = code === 0 ? picked.text.split("\n").filter(function(p) { return /^\//.test(p) }) : []
      // 1 is nothing picked; anything else is a chooser that never opened.
      if (code > 1) root.attachmentFailed(root.problem(code, pickError.text))
      if (complete) complete(paths)
    }
  }

  // Omasnap saves the picture in a folder of its own, which this names; a
  // day later, an unsent one is gone.
  Process {
    id: shooter
    property int generation: 0
    property var done: null
    command: ["sh", "-c", 'dir=$1; mkdir -p -- "$dir" && chmod 700 -- "$dir" || exit 1; '
      + 'find "$dir" -mindepth 1 -maxdepth 1 -mmin +1440 -exec rm -rf -- {} + 2>/dev/null; '
      + 'run=$(mktemp -d -- "$dir/capture.XXXXXX") || exit 1; '
      + 'OMASNAP_SCREENSHOT_DIR=$run omasnap --save; '
      + 'shot=$(find "$run" -maxdepth 1 -type f -name "*.png" -print -quit); '
      + 'if [ -n "$shot" ]; then out="$dir/Screenshot $(date "+%Y-%m-%d at %H.%M.%S")-${run##*.}.png"; mv -f -- "$shot" "$out" && printf "%s\n" "$out"; fi; '
      + 'rm -rf -- "$run"', "sh", root.shotDir]
    stdout: StdioCollector { id: shot }
    stderr: StdioCollector {}
    onExited: function(code) {
      var complete = done
      done = null
      var path = shot.text.trim()
      if (code !== 0 || !path.startsWith(root.shotDir + "/")) path = ""
      if (generation !== root.generation || !root.account || root.signedOut) {
        if (path) root.dropShot({shot: true, path: path})
        if (generation === root.generation && complete) complete("")
        return
      }
      if (complete) complete(path)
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
    property int generation: 0
    environment: ({DOT_COMPANION_ACCOUNT: root.account})
    stdout: StdioCollector { id: olderOutput }
    stderr: StdioCollector {}
    onExited: function(code) { if (generation === root.generation) root.applyOlder(code, olderOutput.text) }
  }

  Process {
    id: fetch
    property int generation: 0
    property bool again: false
    environment: ({DOT_COMPANION_ACCOUNT: root.account})
    stdout: StdioCollector { id: output }
    stderr: StdioCollector {}
    onExited: function(code) {
      if (generation === root.generation) root.apply(code, output.text)
      if (again) { again = false; Qt.callLater(function() { root.refresh(true) }) }
    }
  }

  // Offline, a change to the network's addresses or routes is the sign it
  // may be back: read again once it settles, for whoever is looking.
  Process {
    running: root.offline
    command: ["ip", "-o", "monitor", "address", "route"]
    stdout: SplitParser { onRead: networkSettle.restart() }
  }
  Timer {
    id: networkSettle
    interval: 1500
    onTriggered: {
      if (!root.offline) return
      root.offlineDelay = 0
      root.pausedUntil = 0
      if (root.watching || root.alwaysWatching || root.panelOpen) root.refresh(true)
    }
  }

  // The conversation is shared across bars, so only one timer drives reads.
  Timer {
    interval: root.watching && root.awaitingReply ? 2000 : (root.watching || root.panelOpen ? 5000 : 60000)
    repeat: true
    running: !root.sessionPending && (root.watching || root.panelOpen
      || (root.alwaysWatching && root.account !== "" && !root.signedOut))
    onTriggered: root.refresh()
  }

  // The dictation shortcut, bound here once for the shell rather than by the
  // widget on every bar, from the `dictationShortcut` setting of the widget's
  // shell.json entry, and `dictationShortcutMode`: "hold" dictates while it
  // is held down, rather than from one press to the next. The widgets hold them: the shell's own copy of the bar
  // config, handed to a plugin's service, does not follow changes.
  readonly property string dictationShortcut: {
    var settings = widgets.length > 0 && widgets[0].settings ? widgets[0].settings : {}
    return settings.dictationShortcut ? String(settings.dictationShortcut) : ""
  }
  readonly property bool dictationShortcutHeld: widgets.length > 0 && widgets[0].settings
    && widgets[0].settings.dictationShortcutMode === "hold"
  property alias shortcut: shortcutManager
  ShortcutManager {
    id: shortcutManager
    enabled: root.shell !== null && root.dictationAvailable
    value: root.dictationShortcut
    hold: root.dictationShortcutHeld
  }

  ShellIpc {
    target: "pomartel.dot-companion"
    function sent(): void { root.sent() }
    function refresh(): void { root.refresh() }
    function toggle(): void { root.toggleCard() }
    function settings(): void { var w = root.focusedWidget(); if (w) w.toggleSettingsCard() }
    function open(): void { var w = root.focusedWidget(); if (w) w.open() }
    function close(): void { root.widgets.forEach(function(w) { w.close() }) }
    function dictate(): void { var w = root.dictationOwner || root.focusedWidget(); if (w) w.dictate() }
    function dictateStart(): void {
      if (root.dictationOwner) return
      var w = root.focusedWidget()
      if (w) w.startDictation(!w.panelOpen)
    }
    function dictateStop(): void { if (root.dictationOwner) root.dictationOwner.finishDictation() }
    function dictateCancel(): void { if (root.dictationOwner) root.dictationOwner.cancelDictation() }
  }
}
