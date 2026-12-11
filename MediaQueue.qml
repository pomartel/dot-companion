pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import "Model.js" as Model

// One queue for all panels and both ends of the conversation. Addresses
// travel from the private page output to the worker's stdin, never into
// the conversation model, its cache or a Quickshell command line.
Item {
  id: root

  required property var service
  property var jobs: new Map()
  readonly property bool available: service.account !== "" && !service.signedOut && !service.offline
    && (service.panelOpen || service.watching || service.alwaysWatching)
  onAvailableChanged: Qt.callLater(pump)

  function clear() {
    retry.stop()
    jobs = new Map()
  }

  function pending(id) { return jobs.has("image:" + id) }
  // Third-party addresses stay in memory. Consent covers only this URL
  // and this attempt. Refreshing the page never grants it.
  function deferredHost(id) {
    var job = jobs.get("image:" + id)
    return job && job.manual ? job.host : ""
  }
  function allow(id) {
    var job = jobs.get("image:" + id)
    if (!job || !job.manual || job.busy) return
    job.manual = false
    job.delay = job.due = 0
    jobsChanged()
    pump()
  }

  function failed(id) {
    var job = jobs.get("image:" + id)
    return job && job.delay > 0
  }
  // Multiple panels can show the same picture. Scrolling one away must
  // not lower its priority while another panel still shows it.
  function showing(piece, visible) {
    var job = jobs.get("image:" + piece.modelData.id)
    if (!job) return
    if (visible) job.views.add(piece)
    else job.views.delete(piece)
  }

  // Drop work for messages no longer in the history. A repeat read can
  // replace a temporary URL without restarting a transfer or its backoff.
  function update(page, history, changed) {
    if (!jobs.size && !page.media.length) return
    var retained = new Set()
    if (changed) {
      history.forEach(function(m) {
        if (m.files) m.files.forEach(function(f) { if (f.kind === "image") retained.add(f.id) })
      })
    }
    var notify = false
    jobs.forEach(function(job, key) {
      if (job.kind === "image") {
        if (changed && !retained.has(job.id)) { jobs.delete(key); notify = true }
      } else if (page.presence) jobs.delete(key)
    })
    page.media.forEach(function(line) {
      var fields = line.split("\t")
      var kind = fields[0], id = fields[1], url = fields[2] || ""
      if (!id || id.length > 256 || !Model.ID.test(id) || url.length > 16384) return
      if (kind === "image") {
        if (changed && !retained.has(id)) return
      } else if (!page.presence || !["avatar", "pet", "gaze"].includes(kind)) return
      var key = kind + ":" + id
      var existing = jobs.get(key)
      if (existing && existing.url === url) return
      var host = ""
      if (kind === "image" && !url.startsWith("https://chatgpt.com/backend-api/")) {
        const match = /^https:\/\/([a-z0-9.-]+)(?::\d+)?(?:[/?#]|$)/i.exec(url)
        if (!match) return
        host = match[1]
      }
      if (existing && !host && !existing.host) { existing.url = url; return }
      jobs.set(key, {key: key, kind: kind, id: id, url: url, host: host, manual: !!host,
        due: 0, delay: 0, views: new Set(), busy: false})
      if (kind === "image") notify = true
    })
    if (notify) jobsChanged()
    Qt.callLater(pump)
  }

  // Visible pictures first, then the rest in arrival order. A failed
  // image has its own retry time, including on a page read only once.
  function pump() {
    retry.stop()
    if (!available) return
    for (const worker of [first, second]) {
      if (worker.job) continue
      let next = null, now = Date.now(), wake = Infinity
      jobs.forEach(function(job) {
        if (job.busy || job.manual) return
        if (job.due > now) { wake = Math.min(wake, job.due); return }
        if (!next || (job.views.size && !next.views.size)) next = job
      })
      if (!next) {
        if (isFinite(wake)) { retry.interval = Math.max(1, wake - now); retry.start() }
        return
      }
      next.busy = true
      worker.job = next
      worker.environment = {DOT_COMPANION_ACCOUNT: service.account}
      worker.command = [service.script, "media", service.room, next.kind, next.id]
      worker.running = true
    }
  }

  function finish(job, code, output) {
    // The account, conversation or profile may have changed in flight.
    if (jobs.get(job.key) !== job) return
    if (code !== 0 && job.kind === "image") {
      job.busy = false
      if (job.host) { job.manual = true; jobsChanged(); return }
      job.delay = Math.min(300000, Math.max(30000, job.delay * 2))
      job.due = Date.now() + job.delay
      if (job.delay === 30000) jobsChanged()
      return
    }
    jobs.delete(job.key)
    if (job.kind === "image") { jobsChanged(); return }
    if (code !== 0) return
    if (job.kind === "avatar") {
      if (output.trim() === "changed") service.avatarVersion++
      const path = service.privateDir + "/rooms/" + service.room + "/avatar"
      if (service.avatar === path) return
      service.avatar = path
    } else {
      const base = service.cacheDir + "/pet-" + job.id
      if (job.kind === "pet" && service.pet === base + ".gaze.webp") return
      const sheet = base + (job.kind === "gaze" ? ".gaze.webp" : ".webp")
      if (service.pet === sheet) return
      service.pet = sheet
    }
    service.keep()
  }

  Timer { id: retry; onTriggered: root.pump() }

  component Worker: Process {
    property var job: null
    stdinEnabled: true
    onStarted: {
      if (job.url) write(job.url + "\n")
      stdinEnabled = false
    }
    stdout: StdioCollector { id: result }
    stderr: StdioCollector {}
    onExited: function(code) {
      stdinEnabled = true
      root.finish(job, code, result.text)
      job = null
      Qt.callLater(root.pump)
    }
  }
  Worker { id: first }
  Worker { id: second }
}
