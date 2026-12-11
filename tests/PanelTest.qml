import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "Dot" as Dot

// tests/panel.test.sh places this next to the plugin in an isolated shell.
ShellRoot {
  id: test
  Dot.Service { id: service }
  FileView { id: auth; path: Quickshell.env("CODEX_HOME") + "/auth.json"; atomicWrites: true; blockWrites: true }
  FileView { id: cache; path: service.cacheDir + "/conversation.json"; blockAllReads: true }
  FileView { id: draftFile; path: service.draftPath; blockAllReads: true; printErrors: false }
  FileView { id: requests; path: Quickshell.env("XDG_RUNTIME_DIR") + "/requests"; blockAllReads: true; printErrors: false }
  FileView { id: reactions; path: Quickshell.env("XDG_RUNTIME_DIR") + "/reactions"; blockAllReads: true; printErrors: false }
  FileView { id: dictation; path: Quickshell.env("XDG_RUNTIME_DIR") + "/dictation"; blockAllReads: true; printErrors: false }
  FileView { id: sent; path: Quickshell.env("XDG_RUNTIME_DIR") + "/sent"; blockAllReads: true; printErrors: false }
  FileView { id: dictationFails; path: Quickshell.env("XDG_RUNTIME_DIR") + "/dictation-fails" }
  FileView { id: attached; path: Quickshell.env("XDG_RUNTIME_DIR") + "/attached"; blockAllReads: true; printErrors: false }
  FileView { id: quiet; path: Quickshell.env("XDG_RUNTIME_DIR") + "/quiet.json"; blockWrites: true; printErrors: false }
  FileView { id: notifications; path: Quickshell.env("XDG_RUNTIME_DIR") + "/notifications"; blockAllReads: true; printErrors: false }
  FileView { id: releasePicture; path: Quickshell.env("XDG_RUNTIME_DIR") + "/release-picture"; blockWrites: true; printErrors: false }
  FileView { id: replyStage; path: Quickshell.env("XDG_RUNTIME_DIR") + "/reply-stage"; atomicWrites: true; blockWrites: true }

  PanelWindow {
    anchors { top: true; left: true; right: true }
    implicitHeight: 32
    Item {
      anchors.fill: parent
      property var shell: QtObject { function serviceFor(id) { return service } }
      property string position: "top"
      property int barSize: 32
      property bool vertical: false
      property string fontFamily: Commons.Style.font.family
      property color barForeground: "white"
      property color urgent: "red"
      property bool foregroundAnimationEnabled: false
      property var activePopout: null
      function requestPopout(key) { activePopout = key }
      function releasePopout(key) { activePopout = null }
      function hideTooltip(widget) {}
      // Drawn, so its clock runs, but not seen.
      Dot.Conversation { id: conv; width: 300; height: 200; opacity: 0; strings: Dot.Strings { id: convStrings; language: "en" } }
      Loader {
        id: other
        active: test.sessionTest
        sourceComponent: Dot.BarWidget { bar: other.parent; height: 32; settings: ({language:"en", notifications:"off"}) }
      }
      Dot.BarWidget { id: widget; bar: parent; anchors.right: parent.right; height: 32; settings: ({language:"en", notifications:"off"}) }
    }
  }

  function check(condition, description) { if (!condition) throw Error(description) }
  function box() {
    var item = field.parent
    while (item && item.field !== field) item = item.parent
    return item
  }
  FileView {
    id: translations
    path: Qt.resolvedUrl("Dot/i18n/" + (widget.settings.language || "en") + ".json").toString().replace(/^file:\/\//, "")
    blockAllReads: true
    printErrors: false
  }
  function checkErrors() {
    var catalog = JSON.parse(translations.text())
    for (var key of ["busy", "signInTitle", "unreachable", "noDot", "offlineSend", "offlineFile",
      "fileMissing", "fileEmpty", "uploadError", "openError", "reactionError", "unconfirmed", "emptyMessage",
      "dictationStartError", "dictationStopError", "pickerError", "fileLimit 10", "fileLarge 50"]) {
      var parts = key.split(" ")
      var expected = catalog[parts[0]]
      if (parts.length > 1) expected = expected.arg(parts[1])
      check(widget.errorText(key) === expected, "Untranslated error " + key + " in " + widget.settings.language)
    }
  }
  function checkDraft(height, withFile) {
    var editor = find(box(), function(x) { return x.contentY !== undefined && x.flickableDirection === Flickable.VerticalFlick })
    var cursor = field.mapToItem(editor, 0, field.cursorRectangle.y).y
    check(widget.panelHeight === height && box().expanded === withFile, "Missing layout: " + height + "/" + withFile)
    check(box().height <= box().maxHeight + 1 && editor.contentHeight > editor.height,
      "Draft overflow: " + box().height + "/" + box().maxHeight + ", content " + editor.contentHeight + "/" + editor.height)
    check(cursor >= -1 && cursor + field.cursorRectangle.height <= editor.height + 1,
      "Cursor out of view: " + cursor + "/" + editor.height)
  }
  function find(item, predicate) {
    if (predicate(item)) return item
    for (var child of item.children) {
      var match = find(child, predicate)
      if (match) return match
    }
    return null
  }
  // Messages from..to, alternating sides, a minute apart, some long.
  function history(from, to) {
    var out = []
    for (var i = from; i < to; i++) out.push({id:"h" + i, dot:i % 2 === 0, at:new Date(Date.UTC(2026, 0, 2, 0, i)).toISOString(),
      text:"message " + i + (i % 3 ? "" : " that runs long enough to take more than one line in the list")})
    return out
  }
  // The message shown at `y` in the list, or the one `mid`, and how far
  // from the list's top it is drawn.
  function shownAt(y, mid) {
    var index = -1
    if (mid) { for (var i = 0; i < conv.count; i++) if (conv.model.get(i).mid === mid) index = i }
    else index = conv.indexAt(conv.width / 2, conv.contentY + y)
    var item = index >= 0 ? conv.itemAtIndex(index) : null
    return {mid: index >= 0 ? conv.model.get(index).mid : "", offset: item ? item.y - conv.contentY : NaN}
  }
  function countChoices(item) {
    var count = "source" in item && String(item.source).includes("/reactions/color") ? 1 : 0
    for (var child of item.children) count += countChoices(child)
    return count
  }
  function rsig(id) {
    var message = service.messages.filter(function(m) { return m.id === id })[0]
    return message ? message.rsig : "missing"
  }
  function said(file, what) { file.reload(); return file.text().split("\n").filter(function(l) { return l === what }).length }
  function savedDraft() {
    service.flushDraft()
    draftFile.reload()
    var raw = draftFile.text()
    return raw ? JSON.parse(raw).text : ""
  }
  function readPage(ids) {
    service.apply(0, JSON.stringify({room:"A", member:"dot", window:{full:false, oldest:""},
      items:ids.map(function(id) { return {id:id, dot:false, at:"2026-01-01T00:00:00Z", text:"same"} })}))
  }

  property var panel
  property var field
  property var label
  property int heightBefore
  property string firstReceipt
  property string requestLog
  property double closedAt
  property var anchor
  property string account
  readonly property string restartDraft: "Brouillon après redémarrage\nDeuxième ligne."

  readonly property bool sessionTest: Quickshell.env("DOT_COMPANION_TEST_SESSION") === "1"
  readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR")
  FileView { id: deny; path: test.runtime + "/deny"; blockWrites: true; printErrors: false }
  FileView { id: events; path: test.runtime + "/events"; blockAllReads: true; printErrors: false }
  Process { id: releaseOld; command: ["touch", test.runtime + "/release-picker", test.runtime + "/release-shot", test.runtime + "/release-A"] }
  Process { id: releaseNew; command: ["touch", test.runtime + "/release-B"] }

  // Run separately from the conversation tests so that no messages or
  // uploads from another scenario can pass for one of these operations.
  Timer {
    property int step: 0
    property var ipc
    readonly property string url: "https://chatgpt.com/backend-api/messaging/rooms/B/"
    readonly property string fixture: test.runtime + "/fixture.txt"
    function batch(from, to) {
      var paths = []
      for (var i = from; i <= to; i++) paths.push(test.runtime + "/batch" + i + ".txt")
      service.attach(paths, false)
    }
    function release(ids) {
      Quickshell.execDetached(["touch"].concat(ids.map(function(id) { return test.runtime + "/release-batch" + id })))
    }
    interval: 120; running: test.sessionTest; repeat: true
    onTriggered: {
      try {
        switch (step) {
        case 0:
          if (!service.account || !other.item) return
          for (var child of service.data) if (child && typeof child.dictateStart === "function") ipc = child
          widget.open()
          for (child of widget.data) if ("focusTarget" in child) test.field = child.focusTarget
          break
        case 1:
          if (service.room !== "A") return
          test.account = service.account
          field.text = "First draft"
          auth.setText("{")
          break
        case 2:
          if (!service.sessionPending) return
          check(!service.account && !service.messages.length && !field.visible && !field.text, "Unverified account still visible")
          check(savedDraft() === "First draft", "Unreadable session lost unsaved typing")
          service.send("Never send", null)
          service.attach([fixture], false)
          check(!service.pending.length && !service.attachments.length, "Started work while the session was unknown")
          auth.setText('{"tokens":{"account_id":"A","access_token":"fixture"}}')
          break
        case 3:
          if (service.room !== "A") return
          check(field.text === "First draft" && savedDraft() === field.text, "Same account did not recover its draft")
          widget.pickFiles()
          widget.takeScreenshot()
          service.openSent("shared")
          break
        case 4:
          if (!said(events, "picker started") || !said(events, "shot started") || !said(events, "A started")) return
          auth.setText('{"tokens":{"account_id":"B","access_token":"fixture"}}')
          break
        case 5:
          if (!service.account || service.account === test.account) return
          check(!widget.picking && !widget.shooting && !service.fetchingFiles.shared, "Account switch left work pending")
          widget.open()
          break
        case 6:
          if (service.room !== "B") return
          check(!field.text && !savedDraft(), "Switched accounts with a draft")
          service.openSent("shared")
          releaseOld.running = true
          break
        case 7:
          if (!said(events, "picker finished") || !said(events, "shot finished") || !said(events, "A finished")
              || !said(events, "B started")) return
          break
        case 8:
          events.reload()
          requests.reload()
          check(service.fetchingFiles.shared && !events.text().includes("opened "), "Old download opened or cleared the new download")
          check(!service.attachments.length && !/\/files$/m.test(requests.text()), "Old selection or screenshot uploaded")
          releaseNew.running = true
          break
        case 9:
          if (!said(events, "opened " + service.privateDir + "/rooms/B/downloads/shared/test.txt")) return
          check(!service.fetchingFiles.shared, "Completed download still busy")
          deny.setText("1")
          service.attach([fixture], false)
          break
        case 10:
          if (!service.signedOut) return
          check(!service.uploading && service.uploadFailed && service.attachments.length === 1, "Upload rejection stuck or lost file")
          deny.setText("")
          service.refresh(true)
          break
        case 11:
          if (service.signedOut) return
          check(said(requests, url + "files") === 1 && service.uploadFailed, "Sign-in retried an upload")
          field.text = "Try later"
          widget.submit()
          check(!service.pending.length && field.text === "Try later", "Sent without the refused attachment")
          var retry = find(box(), function(x) { return x.visible && typeof x.retryUpload === "function" })
          check(retry, "No retry button on refused upload")
          retry.retryUpload()
          break
        case 12:
          if (service.uploading) return
          check(service.attachments[0].state === "ready" && said(requests, url + "files") === 2, "Manual retry failed")
          deny.setText("1")
          widget.submit()
          break
        case 13:
          if (!service.signedOut || widget.sending) return
          check(!service.pending.length && !service.messages.some(function(m) { return m.pending }), "Refused message still pending")
          check(field.text === "Try later" && savedDraft() === field.text && service.attachments[0].state === "ready",
            "Refused message lost its text or file")
          deny.setText("")
          service.refresh(true)
          break
        case 14:
          if (service.signedOut) return
          check(!service.pending.length && said(requests, url + "messages") === 1, "Reconnected with a ghost or automatic resend")
          auth.setText('{"tokens":{}}')
          break
        case 15:
          if (!service.sessionPending) return
          check(!field.text && savedDraft() === "Try later", "Incomplete tokens exposed or erased the draft")
          auth.setText('{"tokens":{"account_id":"A","access_token":"fixture"}}')
          break
        case 16:
          if (service.room !== "A") return
          check(!field.text && !savedDraft() && !service.attachments.length, "Another account inherited the recovered draft")
          widget.close()
          // With no Hyprland focus in headless Sway, the first widget
          // stands for the bar on the currently focused monitor.
          service.widgets = [widget, other.item]
          ipc.dictateStart()
          service.widgets = [other.item, widget]
          ipc.dictateStart()
          ipc.dictateStop()
          check(widget.phase === "landing" && !other.item.phase, "Release went to the newly focused bar")
          break
        case 17:
          if (widget.phase !== "") return
          check(!service.dictationOwner && said(dictation, "start") === 1 && said(dictation, "stop") === 1, "Hold did not finish once")
          ipc.dictate()
          service.widgets = [widget, other.item]
          ipc.dictate()
          check(other.item.phase === "landing" && !widget.phase, "Second press started a new dictation")
          break
        case 18:
          if (other.item.phase !== "") return
          check(!service.dictationOwner && said(dictation, "stop") === 2, "Toggle lost its owner")
          ipc.dictateStart()
          service.widgets = [other.item, widget]
          ipc.dictateCancel()
          check(widget.dropped, "Cancel went to the newly focused bar")
          break
        case 19:
          if (widget.phase !== "") return
          check(!service.dictationOwner && said(dictation, "stop") === 3, "Cancel did not stop the microphone")
          ipc.dictateStart()
          check(service.dictationOwner === other.item, "Wrong owner before unloading a bar")
          other.active = false
          break
        case 20:
          if (said(dictation, "stop") < 4) return
          check(!service.dictationOwner && said(dictation, "start") === 4 && said(dictation, "stop") === 4,
            "Unloading the owner did not stop exactly once")
          // A valid selection and screenshot still work after switching.
          widget.openPanel()
          widget.pickFiles()
          break
        case 21:
          if (widget.picking || service.uploading) return
          check(service.attachments.length === 1 && service.attachments[0].path === fixture, "Current selection was ignored")
          service.detach(service.attachments[0].key)
          widget.takeScreenshot()
          break
        case 22:
          if (widget.shooting || service.uploading) return
          check(widget.panelOpen && service.attachments.length === 1 && service.attachments[0].shot, "Current screenshot was ignored")
          service.detach(service.attachments[0].key)
          widget.takeScreenshot()
          service.clearConversation()
          check(!widget.shooting, "Delayed capture was not cancelled")
          test.closedAt = Date.now()
          break
        case 23:
          if (Date.now() - closedAt < 600) return
          check(said(events, "shot started") === 2, "A screenshot started after switching conversations")
          widget.settings = {language:"en", panelHeight:560, notifications:"off"}
          widget.open()
          break
        case 24:
          if (!service.room) return
          checkErrors()
          check(widget.errorText(service.problem(1, "dot-error fileLimit 10")) === "A message can include up to 10 files.",
            "English file limit")
          check(service.problem(1, "unexpected process output") === "unreachable", "Raw process error escaped")
          field.text = Array.from({length:50}, function(_, i) { return "Line " + (i + 1) }).join("\n")
          field.cursorPosition = field.length
          break
        case 25:
          checkDraft(560, false)
          service.attach([fixture], false)
          break
        case 26:
          if (service.uploading) return
          checkDraft(560, true)
          widget.settings = {language:"fr", panelHeight:280, notifications:"off"}
          break
        case 27:
          checkDraft(280, true)
          checkErrors()
          check(widget.errorText(service.problem(1, "dot-error fileLarge 50")) === "Le fichier dépasse 50 Mo.",
            "French file size")
          check(widget.errorText("busy").startsWith("Un envoi"), "French busy message")
          service.detach(service.attachments[0].key)
          field.cursorPosition = 0
          break
        case 28:
          checkDraft(280, false)
          field.cursorPosition = field.length
          break
        case 29:
          checkDraft(280, false)
          field.clear()
          widget.close()
          widget.settings = {language:"fr", notifications:"replies"}
          service.pausedUntil = Date.now() + 60000
          ipc.sentMessage(service.room, "cli")
          service.apply(0, JSON.stringify({room:service.room, member:"dot", items:[
            {id:service.lastId, dot:false, text:"previous"}, {id:"cli", dot:false, text:"local"},
            {id:"localReply", dot:true, text:"answer"}, {id:"phone", dot:false, text:"phone"},
            {id:"remoteReply", dot:true, text:"other answer"}]}))
          check(widget.quiet && widget.messages[widget.messages.length - 1].id === "localReply"
            && !service.watching, "The panel included a phone exchange after a local reply")
          widget.engage()
          check(widget.messages.length === service.messages.length, "Engaging did not reveal the whole exchange")
          // Hold the first three transfers, then finish the second first.
          batch(1, 10)
          break
        case 30:
          if (![1,2,3].every(function(i) { return said(events, "batch" + i + " started") })) return
          check(service.uploading && service.attachments.length === 10 && !said(events, "batch4 started"),
            "Too many uploads started")
          service.detach(service.attachments[4].key)
          batch(11, 11)
          release([2])
          break
        case 31:
          if (!said(events, "batch4 started")) return
          check(!said(events, "batch5 started") && !said(events, "batch6 started"), "Queue skipped a busy slot")
          release([1,3,4,6,7,8,9,10,11])
          break
        case 32:
          if (service.uploading) return
          var ids = service.attachments.map(function(a) { return a.fileId })
          check(ids.join() === "batch1,batch2,batch3,batch4,batch6,batch7,batch8,batch9,batch10,batch11"
            && ids.every(function(id) { return said(events, id + " started") === 1 })
            && !said(events, "batch5 started"), "Missing, repeated or reordered uploads: " + ids)
          service.attachments.forEach(function(a) { service.detach(a.key) })
          batch(12, 15)
          break
        case 33:
          if (![12,13,14].every(function(i) { return said(events, "batch" + i + " started") })) return
          auth.setText('{"tokens":{"account_id":"C","access_token":"fixture"}}')
          break
        case 34:
          if (service.room !== "C") return
          check(!service.attachments.length, "Attachments survived the account switch")
          batch(16, 16)
          release([12,13,14,16])
          break
        case 35:
          if (service.uploading) return
          check(!said(events, "batch15 started") && service.attachments.length === 1
            && service.attachments[0].fileId === "batch16", "Old queue leaked into the new account")
          console.log("SESSION TEST PASSED")
          Qt.quit()
          return
        }
        step++
        console.log("Session test step", step)
      } catch (error) {
        console.error("Session test step", step, error)
        Qt.quit()
      }
    }
  }

  Timer {
    property int step: 0
    interval: 150; running: !test.sessionTest; repeat: true
    onTriggered: {
      try {
        if (Quickshell.env("DOT_COMPANION_TEST_RESTART") === "1") {
          if (!service.account) return
          if (step === 0) {
            check(!service.room && !service.draft, "Restored the draft before matching its conversation")
            widget.open()
            for (var child of widget.data) if ("focusTarget" in child) test.panel = child
            step++
            return
          }
          if (!service.loaded) return
          check(panel.focusTarget.text === restartDraft && savedDraft() === restartDraft, "Restart lost the draft text")
          console.log("DRAFT RESTART TEST PASSED")
          Qt.quit()
          return
        }
        switch (step) {
        case 0:
          if (!service.account) return
          check(!service.messages.length, "Restored another account's disk cache")
          check(!service.draft && !savedDraft(), "Restored another account's draft")
          widget.open()
          for (var child of widget.data) if ("focusTarget" in child) test.panel = child
          test.field = panel.focusTarget
          break
        case 1:
          if (!service.loaded) return
          test.label = find(box().parent, function(x) { return typeof x.text === "string" && x.text.includes(" at ") })
          check(label, "English timestamp missing")
          test.heightBefore = panel.contentHeight
          widget.save({language:"fr"})
          widget.settingsOpen = true
          break
        case 2:
          check(label.text.includes(" à "), "Existing timestamp did not change language")
          check(panel.contentHeight === heightBefore, "Short conversation changed height in settings")
          widget.settingsOpen = false
          // A right click on the icon opens the settings, and a second closes the panel.
          widget.toggleSettingsCard()
          check(widget.panelOpen && widget.settingsOpen, "A right click did not show the settings")
          widget.toggleSettingsCard()
          check(!widget.panelOpen, "A second right click did not close the panel")
          widget.openPanel()
          field.text = "same"
          draftFile.reload()
          check(draftFile.text() === "", "The draft was written before the typing paused")
          check(savedDraft() === "same", "Draft was not saved as it was written")
          test.account = service.account
          service.account = ""
          service.restoreDraft()
          service.account = test.account
          check(savedDraft() === "same", "A session that could not be read erased the draft")
          widget.submit()
          check(!field.text && savedDraft() === "same", "Sending discarded the draft before confirmation")
          break
        case 3:
          if (widget.phase !== "" || !service.pending[0]?.serverId) return
          check(!savedDraft(), "A confirmed send left a draft on disk")
          test.firstReceipt = service.pending[0].serverId
          field.text = "same"
          widget.submit()
          break
        case 4:
          if (widget.phase !== "" || !service.pending[1]?.serverId) return
          readPage(["A", firstReceipt])
          check(service.pending.length === 1, "One receipt cleared both identical messages")
          var second = service.pending[0].serverId
          readPage(["A", firstReceipt, second])
          check(service.pending.length === 0 && service.messages.length === 3, "Second receipt did not confirm its message")
          readPage(["A", second])
          check(service.messages.length === 2, "Deleted message remained visible")
          // A read that lands before the send's receipt.
          var now = new Date().toISOString()
          var flying = {id:"pending:test", dot:false, at:now, text:"fresh", files:[], sig:"", pending:true}
          service.pending = [flying]
          service.messages = service.messages.concat([flying])
          service.apply(0, JSON.stringify({room:"A", member:"dot", window:{full:false, oldest:""}, items:[
            {id:"A", dot:false, at:"2026-01-01T00:00:00Z", text:"same"},
            {id:second, dot:false, at:"2026-01-01T00:00:00Z", text:"same"},
            {id:"fresh1", dot:false, at:now, text:"fresh"}]}))
          check(!service.pending.length && service.messages.filter(function(m) { return m.text === "fresh" }).length === 1,
            "In-flight bubble shown beside its message")
          field.text = "First account draft"
          service.loadOlder()
          break
        case 5:
          check(service.loadingOlder, "Older-page request did not start")
          auth.setText("{}")
          break
        case 6:
          if (!service.signedOut) return
          cache.reload()
          check(!service.messages.length && !field.visible && !field.text && !service.name, "Signed-out panel retained private data")
          check(!cache.text().trim(), "Signed-out cache retained the prior account")
          check(!savedDraft(), "Signed out with a draft still on disk")
          auth.setText('{"tokens":{"account_id":"B","access_token":"fixture"}}')
          break
        case 7:
          if (service.room !== "B" || service.loadingOlder) return
          check(service.messages.length === 1 && service.messages[0].id === "B", "Late read mixed histories")
          cache.reload()
          check(JSON.parse(cache.text()).account === service.account, "Wrong account in cache")
          widget.close()
          requests.reload()
          test.requestLog = requests.text()
          test.closedAt = Date.now()
          service.sent()
          break
        case 8:
          if (Date.now() - closedAt < 4400) return
          requests.reload()
          check(requests.text() === requestLog, "Closed panel polled with notifications off")
          var shown = service.messages.length
          service.apply(5, "")
          check(service.offline && service.messages.length === shown && !service.failed && widget.presence !== "",
            "Going offline dropped the conversation or said nothing")
          check(service.pausedUntil > Date.now(), "Offline reads were not held back")
          field.text = "while offline"
          widget.send()
          check(widget.phase === "" && field.text === "while offline" && !service.pending.length, "Sent while offline")
          check(savedDraft() === "while offline", "Offline draft was not kept on disk")
          field.text = ""
          check(!savedDraft(), "Erasing a draft left it on disk")
          widget.problem = widget.failure("x", 5)
          service.offline = false
          check(widget.problem === "", "Offline send error outlived the outage")
          service.apply(3, "")
          check(service.signedOut && service.messages.length === shown && shown > 0, "Session rejection dropped the conversation")
          // The dictation shortcut is recorded from the keys pressed in its field.
          var wasOpen = widget.panelOpen
          if (!wasOpen) widget.openPanel()
          widget.settingsOpen = true
          var top = field
          while (top.parent) top = top.parent
          var recorder = find(top, function(x) { return x.picked !== undefined && x.held !== undefined })
          check(recorder, "No field to record the dictation shortcut")
          recorder.forceActiveFocus()
          check(recorder.recording && service.shortcut.recording, "Clicking the shortcut field did not record")
          recorder.press(Qt.Key_Meta, Qt.MetaModifier, 133)
          check(recorder.text === "SUPER", "Held modifier not shown while recording")
          recorder.press(Qt.Key_Q, 0, 24)
          check(recorder.refused && recorder.recording, "A key without a modifier was taken")
          recorder.press(Qt.Key_Greater, Qt.MetaModifier | Qt.ShiftModifier, 60)
          check(widget.settings.dictationShortcut === "SUPER + SHIFT + PERIOD" && !recorder.recording
            && !service.shortcut.recording, "Recorded shortcut not saved")
          recorder.forceActiveFocus()
          recorder.press(Qt.Key_Escape, 0, 9)
          check(widget.settings.dictationShortcut === "SUPER + SHIFT + PERIOD" && !recorder.recording, "Escape changed the shortcut")
          recorder.forceActiveFocus()
          recorder.press(Qt.Key_F9, 0, 75)
          check(widget.settings.dictationShortcut === "F9", "A function key alone was not taken")
          recorder.forceActiveFocus()
          recorder.press(Qt.Key_Backspace, 0, 22)
          check(!("dictationShortcut" in widget.settings), "Backspace did not remove the shortcut")
          widget.settingsOpen = false
          if (!wasOpen) widget.close()
          widget.settings = {replyNotifications:"system"}
          check(widget.notifications === "replies" && widget.replyIn === "system", "Old reply setting not carried over")
          widget.saveNotifications("always", widget.replyIn)
          check(widget.settings.notifications === "always" && widget.settings.replyIn === "system"
            && !("replyNotifications" in widget.settings), "Notification settings not saved in place of the old one")
          check(service.alwaysWatching, "Always does not read the conversation")
          widget.settings = {notifications:"replies"}
          widget.showReply("unprompted", false)
          check(!widget.panelOpen && !service.alwaysWatching, "A message the Dot sent by itself showed with Replies")
          // A message from the phone before the reply ends the wait.
          service.sent()
          service.remember("mine")
          var at = "2026-01-01T00:00:00Z"
          service.apply(0, JSON.stringify({room:"B", member:"dot", window:{full:false, oldest:""}, items:[
            {id:service.lastId, dot:false, at:at, text:"before"}, {id:"mine", dot:false, at:at, text:"from here"},
            {id:"phone", dot:false, at:at, text:"from the phone"}, {id:"answer", dot:true, at:at, text:"answer"}]}))
          check(!service.awaitingReply && !service.watching && !widget.panelOpen, "Kept waiting after a message sent elsewhere")
          // Do Not Disturb keeps the panel from opening by itself.
          quiet.setText('{"dnd":true}\n')
          service.quietPath = quiet.path
          check(widget.doNotDisturb, "Do Not Disturb not read from the shell's state")
          widget.showReply("answer", true)
          check(!widget.panelOpen, "A reply opened the panel under Do Not Disturb")
          quiet.setText('{"dnd":false}\n')
          service.doNotDisturb = false
          // A reply opens the panel without a blinking cursor in the box.
          widget.showReply("answer", true)
          field.cursorVisible = true
          check(widget.quiet && widget.panelOpen && !field.cursorVisible, "Cursor shown in a panel opened by a reply")
          widget.engage()
          check(field.cursorVisible === field.activeFocus, "Cursor hidden once the panel was clicked")
          // The pet stops following the pointer once a message is sent, or
          // the panel closes.
          widget.openPanel()
          widget.petWatching = true
          field.text = "watched"
          widget.send()
          check(!widget.petWatching, "The pet still watched the pointer after a send")
          widget.petWatching = true
          widget.close()
          check(!widget.petWatching, "The pet still watched the pointer after the panel closed")
          // Reactions show at once, and go out one at a time, in order.
          service.react("answer", "🦄")
          service.react("bad id", "👍")
          check(!Object.keys(service.reacting).length, "A reaction not among the six, or to a bad ID, was kept")
          service.react("answer", "👍")
          check(rsig("answer") === "+👍", "A reaction did not show at once")
          service.react("answer", "")
          check(rsig("answer") === "", "A reaction taken back still showed")
          service.react("phone", "❤️")
          service.react("refused", "👎")
          check(service.reactionQueue.map(function(r) { return r.mid + r.emoji }).join() === "answer,phone❤️,refused👎",
            "Reactions not queued behind the one going out")
          // A read before ChatGPT has them keeps them over what it brings.
          service.apply(0, JSON.stringify({room:"B", member:"dot", window:{full:false, oldest:""}, items:[
            {id:"phone", dot:false, at:at, text:"from the phone"},
            {id:"answer", dot:true, at:at, text:"answer", reactions:[{emoji:"😂", mine:true}, {emoji:"❤️", mine:false}]}]}))
          check(rsig("answer") === "❤️" && rsig("phone") === "+❤️", "A read replaced reactions on their way")
          // The shell turning Do Not Disturb on is noticed by the next step.
          quiet.setText('{"dnd":true}\n')
          break
        case 9:
          if (service.reactionQueue.length || Object.keys(service.reacting).length) return
          check(service.doNotDisturb, "Do Not Disturb turned on was not noticed")
          quiet.setText('{"dnd":false}\n')
          service.doNotDisturb = false
          reactions.reload()
          var url = "https://chatgpt.com/backend-api/messaging/rooms/B/messages/"
          check(reactions.text() === "POST " + url + 'answer/reactions {"reaction":"👍"}\n'
            + "DELETE " + url + "answer/reactions \n"
            + "POST " + url + 'phone/reactions {"reaction":"❤️"}\n'
            + "POST " + url + 'refused/reactions {"reaction":"👎"}\n', "Reactions sent wrong: " + reactions.text())
          notifications.reload()
          check(notifications.text().includes("The reaction was not saved."), "A reaction not saved said nothing")
          // Dictation, the panel open: Enter ends it and sends what was
          // written with what was said.
          check(service.dictationAvailable && service.dictationTypesBeforeReturning, "Hex dictation not found")
          widget.openPanel()
          field.text = "Hello"
          widget.dictate()
          check(widget.phase === "recording" && !widget.headless, "Dictation did not start in the panel")
          widget.submit()
          check(widget.phase === "landing", "Enter did not end the dictation")
          break
        case 10:
          if (said(dictation, "stop") < 1) return
          check(said(dictation, "start") === 1, "Dictation not started once")
          field.text = "Hello dictated"
          break
        case 11:
          if (widget.phase !== "" || said(sent, "Hello dictated") < 1) return
          check(field.text === "", "A dictated message stayed in the box once sent")
          // Escape during a dictation: what lands is dropped, and the panel
          // closes with the previous draft intact.
          field.text = "Already written"
          widget.dictate()
          widget.cancelDictation()
          check(widget.phase === "landing" && widget.dropped, "A cancelled dictation was not dropped")
          break
        case 12:
          if (said(dictation, "stop") < 2) return
          field.text = "dropped"
          break
        case 13:
          if (widget.phase !== "") return
          check(!widget.panelOpen && field.text === "Already written" && savedDraft() === "Already written"
            && !said(sent, "dropped"), "A cancelled dictation changed the draft or went out")
          field.clear()
          // The panel closed: the dictation goes out unseen.
          widget.dictate()
          check(widget.headless && widget.listening && !widget.panelOpen, "A dictation with the panel closed opened it")
          widget.dictate()
          check(widget.phase === "landing" && widget.delivering, "A second dictate did not end the dictation")
          break
        case 14:
          if (said(dictation, "stop") < 3) return
          widget.landingField.text = "unseen"
          break
        case 15:
          if (widget.phase !== "" || widget.sendingUnseen || said(sent, "unseen") < 1) return
          check(!widget.panelOpen && !widget.landingField.text, "An unseen dictation opened the panel or stayed")
          // Cancelled with the panel closed: nothing goes out.
          widget.dictate()
          widget.cancelDictation()
          break
        case 16:
          if (said(dictation, "stop") < 4) return
          widget.landingField.text = "hidden and dropped"
          break
        case 17:
          if (widget.phase !== "") return
          check(!said(sent, "hidden and dropped") && !widget.panelOpen, "A cancelled unseen dictation went out")
          // Nothing said: nothing goes out.
          sent.reload()
          test.requestLog = sent.text()
          widget.openPanel()
          widget.dictate()
          widget.submit()
          break
        case 18:
          if (said(dictation, "stop") < 5 || widget.phase !== "") return
          sent.reload()
          check(sent.text() === requestLog, "A silent dictation sent something")
          // A dictation that cannot start says why, in the panel.
          dictationFails.setText("yes")
          widget.close()
          widget.dictate()
          break
        case 19:
          if (!widget.problem) return
          check(widget.problem === "Could not start dictation. Check your microphone." && !service.dictationOwner && widget.panelOpen && widget.phase === "" && !widget.headless,
            "A dictation that could not start said nothing: " + widget.problem)
          // The conversation's times and spacing.
          check(conv.duration(93) === "1:33" && conv.duration(5) === "0:05" && conv.duration(3600) === "60:00", "Call durations")
          check(conv.gap("2026-01-01T00:00:00Z", "2026-01-01T00:15:00.123456Z") === 900123 && conv.gap("x", "2026-01-01T00:00:00Z") === 0, "Gaps")
          var day = function(offset, hour) { var d = new Date(); return new Date(d.getFullYear(), d.getMonth(), d.getDate() + offset, hour, 5) }
          check(conv.stamp(day(0, 9).toISOString()).startsWith("Today at "), "Today's stamp: " + conv.stamp(day(0, 9).toISOString()))
          check(conv.stamp(day(-1, 9).toISOString()).startsWith("Yesterday at "), "Yesterday's stamp")
          var older = conv.stamp(day(-9, 9).toISOString())
          check(older.includes(" at ") && !/Today|Yesterday/.test(older)
            && older.includes(String(day(-9, 9).getFullYear())) === (day(-9, 9).getFullYear() !== new Date().getFullYear()), "An older stamp: " + older)
          check(conv.stamp("2020-03-05T12:00:00Z").includes("2020"), "A stamp from another year has no year")
          check(conv.stamp("nope") === "", "A bad time was stamped")
          convStrings.language = "fr"
          test.closedAt = Date.now()
          break
        case 20:
          var today = new Date(); today.setHours(9, 5)
          if (!conv.stamp(today.toISOString()).startsWith("Aujourd’hui à ")) {
            check(Date.now() - closedAt < 3000, "French stamp: " + conv.stamp(today.toISOString()))
            return
          }
          // Leads: none first, a time after 15 minutes, less room on the same side.
          var t = function(min) { return new Date(Date.UTC(2026, 0, 1, 0, min)).toISOString() }
          conv.messages = [{id:"a", dot:true, at:t(0), text:"a"}, {id:"b", dot:true, at:t(1), text:"b"},
            {id:"c", dot:false, at:t(2), text:"c"}, {id:"d", dot:false, at:t(20), text:"d"}]
          var rows = function() { var out = []; for (var i = 0; i < conv.count; i++) { var r = conv.model.get(i); out.push(r.mid + r.lead + (r.stampAt ? "@" : "")) } return out.join() }
          check(rows() === "a0@,b2,c3,d1@", "Rows: " + rows())
          // Rows kept, moved and dropped as messages come and go.
          conv.messages = [{id:"b", dot:true, at:t(1), text:"b"}, {id:"d", dot:false, at:t(20), text:"d edited"}, {id:"e", dot:true, at:t(21), text:"e"}]
          check(rows() === "b0@,d1@,e3" && conv.model.get(1).html.includes("edited"), "Rows after a change: " + rows())
          // A conversation taller than the list, under a header, shown from its end.
          conv.topInset = 60
          conv.maxHeight = 260
          conv.messages = history(10, 40)
          break
        case 21:
          var row = conv.itemAtIndex(conv.count - 1)
          check(row && countChoices(row) === 0, "Closed picker built reaction choices")
          row.picking = true
          check(countChoices(row) === 6, "Open picker missing reaction choices")
          row.picking = false
          // Scrolled to its top, where older messages are asked for.
          conv.atEnd = false
          conv.contentY = conv.originY - conv.topMargin
          test.anchor = shownAt(conv.topInset + 20)
          conv.messages = history(0, 40)
          break
        case 22:
          var after = shownAt(-1, anchor.mid)
          check(conv.count === 40 && !conv.atEnd && Math.abs(after.offset - anchor.offset) < 1,
            "Older messages moved the list: " + JSON.stringify(anchor) + " then " + JSON.stringify(after))
          conv.active = false
          conv.messages = history(0, 41)
          check(conv.count === 40, "Hidden list updated rows")
          conv.active = true
          check(conv.count === 41 && !conv.atEnd && Math.abs(shownAt(-1, anchor.mid).offset - anchor.offset) < 1,
            "Reopening did not catch up at the scroll anchor")
          // A new conversation drops the reactions still waiting.
          service.react("answer", "✅")
          service.react("phone", "✅")
          service.clearConversation()
          check(!Object.keys(service.reacting).length && !service.reactionQueue.length, "Reactions outlived their conversation")
          service.react("answer", "✅")
          check(!Object.keys(service.reacting).length, "Reacted without a conversation")
          // Files go in as they are added; one that cannot is dropped, and
          // the panel says why.
          widget.openPanel()
          service.attach([Quickshell.env("CODEX_HOME") + "/auth.json", "/nowhere/gone.png"], false)
          check(service.attachments.length === 2 && service.uploading && service.attachments[1].image, "Files not added")
          break
        case 23:
          if (service.uploading) return
          check(service.attachments.length === 1 && service.attachments[0].state === "ready"
            && service.attachments[0].fileId === "CalpicoFile_t", "Upload: " + JSON.stringify(service.attachments))
          check(widget.problem === "Choose a readable file to send.", "A file that could not go in said nothing: " + widget.problem)
          // A message of files alone goes out, naming them, and shows them
          // while on its way.
          field.text = ""
          widget.submit()
          check(!service.attachments.length && service.pending.length === 1 && service.pending[0].files.length === 1,
            "The files did not move to the message")
          break
        case 24:
          if (widget.phase !== "" || service.room !== "B" || service.pending.some(function(m) { return !m.serverId })) return
          attached.reload()
          check(attached.text().trim() === '[{"type":"file","file_id":"CalpicoFile_t"}]', "Sent files: " + attached.text())
          service.attach(["/nowhere/a", "/nowhere/b"], false)
          service.detach(service.attachments[0].key)
          check(service.attachments.length === 1 && service.attachments[0].path === "/nowhere/b", "A file was not taken out")
          service.detach(service.attachments[0].key)
          field.text = "Retry this draft"
          widget.submit()
          break
        case 25:
          if (widget.phase !== "") return
          check(widget.problem && field.text === "Retry this draft" && savedDraft() === "Retry this draft",
            "A failed send lost its draft")
          service.apply(0, JSON.stringify({room:"new-room", member:"dot", items:[]}))
          check(!field.text && !savedDraft(), "A different conversation inherited the draft")
          service.apply(0, JSON.stringify({room:"B", member:"dot", items:[]}))
          field.text = restartDraft
          check(savedDraft() === restartDraft, "The draft is missing before restart")
          widget.close()
          widget.settings = {notifications:"replies", replyIn:"system"}
          service.sent()
          break
        case 26:
          // Let the immediate read finish before making the first reply available.
          if (service.lastId !== "B") return
          check(service.awaitingReply && service.watching && !widget.panelOpen, "Did not watch for the first reply with the panel closed")
          replyStage.setText("1")
          break
        case 27:
          notifications.reload()
          if (!notifications.text().includes("Rephrased question.")) return
          check(service.lastId === "rephrase" && !service.awaitingReply && service.watching && !widget.panelOpen,
            "The reformulation did not leave the conversation watched for a follow-up")
          test.closedAt = Date.now()
          replyStage.setText("2")
          break
        case 28:
          notifications.reload()
          if (!notifications.text().includes("Final answer.")) return
          check(Date.now() - closedAt >= 4000, "Kept polling at the first-reply cadence after the reformulation")
          check(service.lastId === "final" && !widget.panelOpen, "Did not detect the follow-up with the panel closed")
          var notices = notifications.text().split("\n").filter(function(line) {
            return line.endsWith(" Rephrased question.") || line.endsWith(" Final answer.")
          })
          check(notices.length === 2 && notices[0].endsWith(" Rephrased question.") && notices[1].endsWith(" Final answer."),
            "The two replies did not produce one notification each, in order")
          service.apply(0, JSON.stringify({room:"B", member:"dot", items:[
            {id:"final", dot:true, text:"Final answer."}, {id:"remote", dot:false, text:"From phone"},
            {id:"other", dot:true, text:"Phone answer."}]}))
          check(!service.watching && !service.awaitingReply, "The phone did not end follow-up tracking")
          replyStage.setText("3")
          widget.open()
          break
        case 29:
          if (service.lastId !== "photos") return
          if (said(requests, "https://chatgpt.com/backend-api/test-picture/late") === 0) return
          check(service.messages[0].text.trim() === "Pictures follow" && service.media.pending("late"),
            "Reading text waited for the picture")
          cache.reload()
          check(!cache.text().includes("test-picture/"), "Temporary addresses in the disk cache")
          // Refresh while the fifth file is still loading. Failed downloads
          // should be on hold and in-flight work should not be duplicated.
          test.requestLog = requests.text()
          service.refresh(true)
          break
        case 30:
          requests.reload()
          if (requests.text() === requestLog) return
          releasePicture.setText("yes")
          break
        case 31:
          var photo = find(box().parent, function(x) { return "source" in x && String(x.source).endsWith("/files/late") })
          if (!photo || photo.status !== Image.Ready) return
          for (var id of ["a", "b", "c", "d", "late"])
            check(said(requests, "https://chatgpt.com/backend-api/test-picture/" + id) === 1, "Repeated image request for " + id)
          check(service.media.pending("a") && !service.media.pending("late"), "One failure blocked a later picture")
          // Advance just one retry without waiting half a minute.
          var failed = service.media.jobs.get("image:a")
          check(failed.delay === 30000, "First retry did not back off")
          failed.due = 0
          service.media.pump()
          break
        case 32:
          var retried = service.media.jobs.get("image:a")
          if (retried.busy) return
          check(retried.delay === 60000 && said(requests, "https://chatgpt.com/backend-api/test-picture/a") === 2,
            "Retry did not run independently of a page refresh")
          notifications.reload()
          check(!notifications.text().includes("Phone answer."), "Announced a phone reply")
          check(said(requests, "https://pics.test/preview") === 0, "Automatic third-party contact")
          var piece = find(box().parent, function(x) { return x.host === "pics.test" })
          var button = piece && find(piece, function(x) { return typeof x.openAttachment === "function" })
          check(button && button.opens, "The external preview lacks a load button")
          button.openAttachment()
          break
        case 33:
          if (service.media.pending("photos~md0")) return
          check(said(requests, "https://pics.test/preview") === 1, "Click did not load one preview")
          widget.close()
          replyStage.setText("0")
          console.log("PANEL TEST PASSED")
          Qt.quit()
          break
        }
        step++
      } catch (error) {
        console.error("Panel test step", step, error)
        Qt.quit()
      }
    }
  }
}
