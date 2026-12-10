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
  FileView { id: requests; path: Quickshell.env("XDG_RUNTIME_DIR") + "/requests"; blockAllReads: true; printErrors: false }
  FileView { id: reactions; path: Quickshell.env("XDG_RUNTIME_DIR") + "/reactions"; blockAllReads: true; printErrors: false }
  FileView { id: notifications; path: Quickshell.env("XDG_RUNTIME_DIR") + "/notifications"; blockAllReads: true; printErrors: false }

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
      Dot.BarWidget { id: widget; bar: parent; anchors.right: parent.right; height: 32; settings: ({language:"en", notifications:"off"}) }
    }
  }

  function check(condition, description) { if (!condition) throw Error(description) }
  function find(item, predicate) {
    if (predicate(item)) return item
    for (var child of item.children) {
      var match = find(child, predicate)
      if (match) return match
    }
    return null
  }
  function rsig(id) {
    var message = service.messages.filter(function(m) { return m.id === id })[0]
    return message ? message.rsig : "missing"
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

  Timer {
    property int step: 0
    interval: 150; running: true; repeat: true
    onTriggered: {
      try {
        switch (step) {
        case 0:
          if (!service.account) return
          check(!service.messages.length, "Restored another account's disk cache")
          widget.open()
          for (var child of widget.data) if ("focusTarget" in child) test.panel = child
          test.field = panel.focusTarget
          break
        case 1:
          if (!service.loaded) return
          test.label = find(field.parent.parent.parent, function(x) { return typeof x.text === "string" && x.text.includes(" at ") })
          check(label, "English timestamp missing")
          test.heightBefore = panel.contentHeight
          widget.save({language:"fr"})
          widget.settingsOpen = true
          break
        case 2:
          check(label.text.includes(" à "), "Existing timestamp did not change language")
          check(panel.contentHeight === heightBefore, "Short conversation changed height in settings")
          widget.settingsOpen = false
          field.text = "same"
          widget.submit()
          break
        case 3:
          if (widget.phase !== "" || !service.pending[0]?.serverId) return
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
          widget.problem = widget.failure("x", 5)
          service.offline = false
          check(widget.problem === "", "Offline send error outlived the outage")
          service.apply(3, "")
          check(service.signedOut && service.messages.length === shown && shown > 0, "Session rejection dropped the conversation")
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
          break
        case 9:
          if (service.reactionQueue.length || Object.keys(service.reacting).length) return
          reactions.reload()
          var url = "https://chatgpt.com/backend-api/messaging/rooms/B/messages/"
          check(reactions.text() === "POST " + url + 'answer/reactions {"reaction":"👍"}\n'
            + "DELETE " + url + "answer/reactions \n"
            + "POST " + url + 'phone/reactions {"reaction":"❤️"}\n'
            + "POST " + url + 'refused/reactions {"reaction":"👎"}\n', "Reactions sent wrong: " + reactions.text())
          notifications.reload()
          check(notifications.text().includes("The reaction was not saved."), "A reaction not saved said nothing")
          // A new conversation drops the reactions still waiting.
          service.react("answer", "✅")
          service.react("phone", "✅")
          service.clearConversation()
          check(!Object.keys(service.reacting).length && !service.reactionQueue.length, "Reactions outlived their conversation")
          service.react("answer", "✅")
          check(!Object.keys(service.reacting).length, "Reacted without a conversation")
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
