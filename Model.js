.pragma library

var ID = /^[a-zA-Z0-9_~-]+$/

var ATTACHMENT_LIMIT = 10
var PAGE_SIZE = 32
var HISTORY_LIMIT = 600
var PANEL_SECONDS = 600
var SYSTEM_MIN = 8
var SYSTEM_MAX = 30

function notificationSeconds(value, system) {
  var seconds = Number(value)
  if (isNaN(seconds)) seconds = SYSTEM_MIN
  if (seconds <= 0) return 0
  return Math.max(system ? SYSTEM_MIN : 0, Math.min(system ? SYSTEM_MAX : PANEL_SECONDS, Math.round(seconds)))
}

// The six reactions ChatGPT offers first, in its order, and ChatGPT's
// picture of each, in reactions/.
var REACTIONS = ["❤️", "👍", "👎", "‼️", "😂", "✅"]
var GLYPHS = {"👍": "thumbs-up", "👎": "thumbs-down", "❤️": "heart", "😂": "joy", "‼️": "exclamation", "✅": "check"}

// The reactions to a message, checked: the Dot's first, then the user's, one
// each, among the six.
function reactions(list) {
  var dot = "", mine = ""
  if (Array.isArray(list)) for (var i = 0; i < list.length; i++) {
    var r = list[i]
    if (!r || REACTIONS.indexOf(r.emoji) < 0) continue
    if (r.mine === true) mine = mine || r.emoji
    else dot = dot || r.emoji
  }
  var out = []
  if (dot) out.push({emoji: dot, mine: false})
  if (mine) out.push({emoji: mine, mine: true})
  return out
}

// The reactions of `list` with the user's set to `emoji`, or taken back for "".
function withMine(list, emoji) {
  var out = (list || []).filter(function(r) { return !r.mine })
  if (emoji) out.push({emoji: emoji, mine: true})
  return out
}

// A mark that tells two states of a message's reactions apart.
function reactionSig(list) {
  return (list || []).map(function(r) { return (r.mine ? "+" : "") + r.emoji }).join(" ")
}

// What came with a message, checked: images the script downloaded, files and
// calls to name, links to open. Nothing else gets through.
function attachments(list, room, directory) {
  var files = []
  if (!Array.isArray(list)) return files
  for (var i = 0; i < list.length; i++) {
    var file = list[i]
    if (!file || !ID.test(String(file.id))) continue
    var name = typeof file.name === "string" ? file.name.replace(/[\u0000-\u001f\u007f]/g, " ").trim().slice(0, 120) : ""
    if (file.kind === "image") {
      var path = String(file.path || "")
      if (!directory || path !== directory + "/rooms/" + room + "/files/" + file.id) continue
      files.push({kind: "image", id: String(file.id), preview: file.preview === true, name: name, path: path,
        w: Math.max(0, Math.round(Number(file.w)) || 0), h: Math.max(0, Math.round(Number(file.h)) || 0)})
    } else if (file.kind === "file") {
      files.push({kind: "file", id: String(file.id), name: name, file: ID.test(String(file.file || "")) ? String(file.file) : ""})
    } else if (file.kind === "link") {
      var url = String(file.url || "")
      if (!/^https?:\/\/[^\s"'<>]+$/.test(url)) continue
      files.push({kind: "link", id: String(file.id), name: name || url, url: url})
    } else if (file.kind === "call") {
      files.push({kind: "call", id: String(file.id), name: "", seconds: Math.max(0, Math.round(Number(file.seconds)) || 0)})
    }
  }
  return files
}

// The reply of `dot.sh messages`, checked: {room, member, name, avatar, pet,
// presence, items} or null. `name`, `avatar` and `pet` are "" when the reply
// does not carry them. Only local media of this account is accepted.
function parse(text, directory) {
  var data
  try { data = JSON.parse(text) } catch (e) { return null }
  if (!data || typeof data !== "object" || typeof data.room !== "string" || !ID.test(data.room)
      || typeof data.member !== "string" || !ID.test(data.member)
      || !Array.isArray(data.items)) return null
  var items = []
  for (var i = Math.max(0, data.items.length - PAGE_SIZE); i < data.items.length; i++) {
    var item = data.items[i]
    if (!item || !ID.test(String(item.id)) || typeof item.text !== "string") continue
    var files = attachments(item.files, data.room, directory)
    var reacted = reactions(item.reactions)
    // `sig` tells two states of what came with a message apart, `rsig` two
    // states of its reactions.
    items.push({id: String(item.id), dot: item.dot === true, at: String(item.at || "").slice(0, 40),
      text: item.text.slice(0, 8000), files: files, sig: files.length ? JSON.stringify(files) : "",
      reactions: reacted, rsig: reactionSig(reacted)})
  }
  var name = typeof data.name === "string" ? data.name.replace(/[\u0000-\u001f\u007f]/g, " ").trim().slice(0, 40) : ""
  var avatar = directory && data.avatar === directory + "/rooms/" + data.room + "/avatar" ? data.avatar : ""
  var pet = typeof data.pet === "string" && /^\/[^\s?#%]*\/pomartel\.dot-companion\/pet-[a-z0-9-]+(\.gaze)?\.webp$/.test(data.pet) ? data.pet : ""
  var presence = data.presence && typeof data.presence === "object" ? {paused: data.presence.paused === true} : null
  return {room: String(data.room), member: String(data.member), name: name, avatar: avatar, pet: pet,
    presence: presence, items: items, account: data.account || "",
    window: data.window || null}
}

// Receipts take precedence. Before a receipt lands, only a new message
// with matching text and time can stand in for one pending bubble.
function reconcile(pending, previous, merged) {
  var ids = new Set(merged.map(function(m) { return m.id }))
  var known = new Set(previous.map(function(m) { return m.id }))
  var claimed = new Set(pending.map(function(m) { return m.serverId }))
  var matched = []
  var remaining = pending.filter(function(m) {
    if (m.serverId) return !ids.has(m.serverId)
    var since = Date.parse(m.at) - 120000
    var match = merged.find(function(said) {
      return !said.dot && !known.has(said.id) && !claimed.has(said.id) && said.text.trim() === m.text
        && Date.parse(String(said.at).replace(/(\.\d{3})\d+/, "$1")) >= since
    })
    if (!match) return true
    matched.push(match.id)
    claimed.add(match.id)
    return false
  })
  return {pending: remaining, matched: matched}
}

// Follow the page in order. A phone message ends the local exchange,
// even after the first reply, without swallowing an earlier local reply
// on the same page. "Always" can still announce a later, unrelated reply.
function notification(items, lastId, tracking, always, sentIds) {
  var result = {message: null, prompted: false, tracking: tracking}
  if (!tracking && !always) return result
  var i = items.length - 1
  if (lastId) {
    while (i >= 0 && items[i].id !== lastId) i--
  } else {
    if (!tracking) return result
    while (i >= 0 && (items[i].dot || sentIds.indexOf(items[i].id) < 0)) i--
    if (i < 0) {
      // A receipt known to the panel may still be absent from the first page.
      if (sentIds.length) return result
      i = items.length - 1
      while (i >= 0 && items[i].dot) i--
      if (i < 0) return result
    }
  }
  for (i++; i < items.length; i++) {
    var item = items[i]
    if (!item.dot) {
      result.tracking = tracking && sentIds.indexOf(item.id) >= 0
    } else if (always || result.tracking) {
      result.message = item
      result.prompted = result.tracking
    }
  }
  return result
}

// `store` with the messages of `items` added or brought up to date, oldest
// first and at most `cap` of them, the newest kept. Returns `store` itself
// when nothing changed, so a caller can tell.
function merge(store, items, cap) {
  var byId = Object.create(null), changed = false, i
  for (i = 0; i < store.length; i++) byId[store[i].id] = store[i]
  for (i = 0; i < items.length; i++) {
    var known = byId[items[i].id]
    if (known && known.text === items[i].text && known.at === items[i].at && known.dot === items[i].dot
        && (known.sig || "") === (items[i].sig || "") && (known.rsig || "") === (items[i].rsig || "")) continue
    byId[items[i].id] = items[i]
    changed = true
  }
  if (!changed) return store
  var list = []
  for (var id in byId) list.push(byId[id])
  list.sort(function(a, b) { return a.at < b.at ? -1 : a.at > b.at ? 1 : a.id < b.id ? -1 : a.id > b.id ? 1 : 0 })
  return cap > 0 && list.length > cap ? list.slice(list.length - cap) : list
}


// The most recent page replaces the interval it covers. Older pages loaded by
// scrolling stay in memory. Keep timestamp ties at an ambiguous page boundary.
function latest(store, page, cap) {
  var ids = new Set(page.items.map(function(m) { return m.id }))
  var boundary = page.window ? page.window.oldest : (page.items.length ? page.items[0].at : "")
  var hasEarlier = page.window ? page.window.full : page.items.length >= PAGE_SIZE
  var deleted = new Set(page.window ? page.window.deleted || [] : [])
  var retained = store.filter(function(m) {
    return !deleted.has(m.id) && (ids.has(m.id) || (hasEarlier && boundary && m.at <= boundary))
  })
  return merge(retained.length === store.length ? store : retained, page.items, cap)
}
