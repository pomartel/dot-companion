.pragma library

var ID = /^[a-zA-Z0-9_~-]+$/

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
function attachments(list, room) {
  var files = []
  if (!Array.isArray(list)) return files
  for (var i = 0; i < list.length && files.length < 6; i++) {
    var file = list[i]
    if (!file || !ID.test(String(file.id))) continue
    var name = typeof file.name === "string" ? file.name.replace(/[\u0000-\u001f\u007f]/g, " ").trim().slice(0, 120) : ""
    if (file.kind === "image") {
      var path = String(file.path || "")
      if (!new RegExp("^/[^\\s?#%]*/pomartel\\.dot-companion/rooms/" + room + "/files/" + file.id + "$").test(path)) continue
      files.push({kind: "image", id: String(file.id), name: name, path: path,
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
// does not carry them; `presence` is null then, {paused, seen} otherwise, with
// `seen` the time of the Dot's last check-in in milliseconds, or 0.
function parse(text) {
  var data
  try { data = JSON.parse(text) } catch (e) { return null }
  if (!data || typeof data !== "object" || typeof data.room !== "string" || !ID.test(data.room)
      || typeof data.member !== "string" || !ID.test(data.member)
      || !Array.isArray(data.items)) return null
  var items = []
  for (var i = Math.max(0, data.items.length - 32); i < data.items.length; i++) {
    var item = data.items[i]
    if (!item || !ID.test(String(item.id)) || typeof item.text !== "string") continue
    var files = attachments(item.files, data.room)
    var reacted = reactions(item.reactions)
    // `sig` tells two states of what came with a message apart, `rsig` two
    // states of its reactions.
    items.push({id: String(item.id), dot: item.dot === true, at: String(item.at || "").slice(0, 40),
      text: item.text.slice(0, 8000), files: files, sig: files.length ? JSON.stringify(files) : "",
      reactions: reacted, rsig: reactionSig(reacted)})
  }
  var name = typeof data.name === "string" ? data.name.replace(/[\u0000-\u001f\u007f]/g, " ").trim().slice(0, 40) : ""
  var avatar = typeof data.avatar === "string" && new RegExp("^/[^\\s?#%]*/pomartel\\.dot-companion/rooms/" + data.room + "/avatar$").test(data.avatar) ? data.avatar : ""
  var pet = typeof data.pet === "string" && /^\/[^\s?#%]*\/pomartel\.dot-companion\/pet-[a-z0-9-]+(\.gaze)?\.webp$/.test(data.pet) ? data.pet : ""
  var presence = null
  if (data.presence && typeof data.presence === "object") {
    var seen = typeof data.presence.seen === "string" && /^\d{4}-\d\d-\d\dT[\d:.]+(Z|[+-]\d\d:\d\d)$/.test(data.presence.seen)
      ? Date.parse(data.presence.seen) : 0
    presence = {paused: data.presence.paused === true, seen: isFinite(seen) && seen > 0 ? seen : 0}
  }
  return {room: String(data.room), member: String(data.member), name: name, avatar: avatar, pet: pet,
    presence: presence, items: items, account: data.account || "",
    window: data.window || null}
}

// How many of the Dot's messages in `items` come after the message `lastId`.
// With no message known yet, they are counted after the user's own last one
// when `sent` says a message has just gone out, and not at all otherwise.
// A caller that is not waiting for a reply does not ask.
function fresh(items, lastId, sent) {
  var from = -1, i
  if (lastId) {
    for (i = items.length - 1; i >= 0 && from < 0; i--) if (items[i].id === lastId) from = i
  } else {
    if (!sent) return 0
    for (i = items.length - 1; i >= 0 && from < 0; i--) if (!items[i].dot) from = i
    if (from < 0) return 0
  }
  var count = 0
  for (i = from + 1; i < items.length; i++) if (items[i].dot) count++
  return count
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
  var hasEarlier = page.window ? page.window.full : page.items.length >= 32
  var deleted = new Set(page.window ? page.window.deleted || [] : [])
  var retained = store.filter(function(m) {
    return !deleted.has(m.id) && (ids.has(m.id) || (hasEarlier && boundary && m.at <= boundary))
  })
  return merge(retained.length === store.length ? store : retained, page.items, cap)
}
