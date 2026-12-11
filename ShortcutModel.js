.pragma library

// The dictation shortcut, bound in Hyprland at runtime, as OmaCal binds its
// quick add: the same parsing, the same check against `hyprctl binds`, and a
// binding tagged with its own description so the plugin only ever unbinds
// what it bound.
var DEFAULT = ""
var DESCRIPTION = "Dictate to the Dot"
// Held down, the key dictates until it is let go: Omarchy's push-to-talk,
// one binding for the press and one for the release.
var RELEASE_DESCRIPTION = "Send the dictation to the Dot"
var COMMAND = "omarchy-shell pomartel.dot-companion dictate"
var START = "omarchy-shell pomartel.dot-companion dictateStart"
var STOP = "omarchy-shell pomartel.dot-companion dictateStop"
var OWNER_GLOBAL = "__dot_companion_shortcut_owner"
var MODIFIERS = { SUPER: 64, CTRL: 4, ALT: 8, SHIFT: 1 }
// Punctuation as typed, by the name Hyprland gives its key.
var SYMBOLS = { ".": "PERIOD", ",": "COMMA", "/": "SLASH", ";": "SEMICOLON", "'": "APOSTROPHE", "`": "GRAVE",
  "-": "MINUS", "=": "EQUAL", "[": "BRACKETLEFT", "]": "BRACKETRIGHT", "\\": "BACKSLASH" }
var KEY = /^(?:[A-Z0-9]|F(?:[1-9]|[12][0-9]|3[0-5])|SPACE|RETURN|TAB|INSERT|DELETE|HOME|END|PAGE_UP|PAGE_DOWN|PERIOD|COMMA|SLASH|SEMICOLON|APOSTROPHE|GRAVE|MINUS|EQUAL|BRACKETLEFT|BRACKETRIGHT|BACKSLASH|LEFT|RIGHT|UP|DOWN)$/

// "super + ." as { text: "SUPER + PERIOD", mask, key }; "" as no shortcut;
// null when it is not modifiers and one key. A function key, such as F9,
// needs no modifier: it types nothing.
function parse(value) {
  var raw = String(value || "").trim()
  if (!raw) return { text: "", mask: 0, key: "" }
  var tokens = raw.toUpperCase().split(/\s*\+\s*|\s+/).filter(Boolean)
  var key = tokens.pop()
  key = SYMBOLS[key] || key
  if (!KEY.test(key)) return null
  var mask = 0
  var seen = {}
  for (var i = 0; i < tokens.length; i++) {
    var modifier = tokens[i] === "CONTROL" ? "CTRL" : tokens[i]
    if (!MODIFIERS[modifier] || seen[modifier]) return null
    seen[modifier] = true
    mask += MODIFIERS[modifier]
  }
  if (!mask && !/^F\d+$/.test(key)) return null
  var mods = ["SUPER", "CTRL", "ALT", "SHIFT"].filter(function(m) { return seen[m] })
  return { text: mods.concat([key]).join(" + "), mask: mask, key: key }
}

// Qt's key codes and modifier flags, for a shortcut recorded from the keys
// pressed rather than typed out.
var QT_MODIFIERS = [["SUPER", 0x10000000], ["CTRL", 0x04000000], ["ALT", 0x08000000], ["SHIFT", 0x02000000]]
var QT_MODIFIER_KEYS = { 0x01000022: "SUPER", 0x01000053: "SUPER", 0x01000054: "SUPER", 0x01000021: "CTRL",
  0x01000023: "ALT", 0x01000020: "SHIFT" }
var QT_KEYS = { 0x20: "SPACE", 0x01000004: "RETURN", 0x01000005: "RETURN", 0x01000001: "TAB", 0x01000006: "INSERT",
  0x01000007: "DELETE", 0x01000010: "HOME", 0x01000011: "END", 0x01000016: "PAGE_UP", 0x01000017: "PAGE_DOWN",
  0x01000012: "LEFT", 0x01000013: "UP", 0x01000014: "RIGHT", 0x01000015: "DOWN" }
// Hyprland matches a binding on the key's unshifted symbol, while Qt names
// what Shift made of it: the digit or punctuation key is then found by where
// it is on the keyboard.
var SCAN_CODES = { 10: "1", 11: "2", 12: "3", 13: "4", 14: "5", 15: "6", 16: "7", 17: "8", 18: "9", 19: "0",
  20: "MINUS", 21: "EQUAL", 34: "BRACKETLEFT", 35: "BRACKETRIGHT", 47: "SEMICOLON", 48: "APOSTROPHE",
  49: "GRAVE", 51: "BACKSLASH", 59: "COMMA", 60: "PERIOD", 61: "SLASH" }

// The keys held down so far, from a key press: `text` as Hyprland spells it,
// and `done` once a key other than a modifier completes it. `invalid` when
// that key cannot be bound, or needs a modifier it came without.
function recorded(key, modifiers, scanCode) {
  var held = {}
  QT_MODIFIERS.forEach(function(m) { if (modifiers & m[1]) held[m[0]] = true })
  if (QT_MODIFIER_KEYS[key]) held[QT_MODIFIER_KEYS[key]] = true
  var mods = ["SUPER", "CTRL", "ALT", "SHIFT"].filter(function(m) { return held[m] })
  if (QT_MODIFIER_KEYS[key]) return { done: false, invalid: false, text: mods.join(" + ") }
  var name = ""
  if (key >= 0x41 && key <= 0x5a) name = String.fromCharCode(key)
  else if (key >= 0x01000030 && key <= 0x01000052) name = "F" + (key - 0x01000030 + 1)
  else if (QT_KEYS[key]) name = QT_KEYS[key]
  else if (held.SHIFT && SCAN_CODES[scanCode]) name = SCAN_CODES[scanCode]
  else if (key >= 0x30 && key <= 0x39) name = String.fromCharCode(key)
  else if (key > 0x20 && key < 0x7f) name = SYMBOLS[String.fromCharCode(key)] || ""
  var shortcut = name ? parse(mods.concat([name]).join(" + ")) : null
  return shortcut ? { done: true, invalid: false, text: shortcut.text }
    : { done: false, invalid: true, text: mods.concat(name ? [name] : []).join(" + ") }
}

// The output of `hyprctl binds`, one object a binding.
function bindings(text) {
  return String(text).split(/\n\s*\n/).map(function(block) {
    var result = {}
    block.split("\n").forEach(function(line) {
      var match = line.match(/^\s*(\w+):\s*(.*?)\s*$/)
      if (match) result[match[1]] = match[2]
    })
    result.key = String(result.key || "").split(" + ").pop().toUpperCase()
    result.modmask = Number(result.modmask)
    return result
  }).filter(function(b) { return b.key })
}

function same(binding, shortcut) {
  return binding.modmask === shortcut.mask && binding.key === shortcut.key && !binding.submap
}

// The binding of something else already on this shortcut.
function ours(binding) {
  return binding.description === DESCRIPTION || binding.description === RELEASE_DESCRIPTION
}

function conflict(list, shortcut) {
  if (!shortcut.text) return null
  return list.filter(function(b) { return same(b, shortcut) && !ours(b) })[0] || null
}

// The Lua that takes back what the plugin bound and binds `next`, to toggle
// a dictation or, with `hold`, to dictate while it is held.
function registerCode(list, previous, next, owner, hold) {
  var code = ""
  var owned = list.filter(function(b) { return ours(b) && !b.submap }).map(function(b) {
    return ["SUPER", "CTRL", "ALT", "SHIFT"].filter(function(m) { return b.modmask & MODIFIERS[m] }).concat([b.key]).join(" + ")
  })
  owned.concat([previous, next]).filter(Boolean).forEach(function(value, index, values) {
    if (values.indexOf(value) !== index) return
    var shortcut = parse(value)
    if (shortcut && !conflict(list, shortcut) && list.some(function(b) { return same(b, shortcut) && ours(b) }))
      code += "hl.unbind(" + JSON.stringify(shortcut.text) + "); "
  })
  var key = JSON.stringify(next)
  if (next && hold) code += "o.bind_hold(" + key + ", " + JSON.stringify(DESCRIPTION) + ", " + JSON.stringify(START) + ", "
    + JSON.stringify(RELEASE_DESCRIPTION) + ", " + JSON.stringify(STOP) + "); "
  else if (next) code += "hl.bind(" + key + ", hl.dsp.exec_cmd(" + JSON.stringify(COMMAND) + "), {description=" + JSON.stringify(DESCRIPTION) + "}); "
  return code + "_G." + OWNER_GLOBAL + " = " + JSON.stringify(owner)
}

// While a shortcut is recorded, Hyprland passes every key to the panel: an
// empty submap of the plugin's own, left as soon as the recording ends.
var RECORD_SUBMAP = "dot-companion-record"
function recordCode() {
  return "hl.define_submap(" + JSON.stringify(RECORD_SUBMAP) + ", function() hl.bind(\"F35\", hl.dsp.submap(\"reset\")) end); "
    + "hl.dispatch(hl.dsp.submap(" + JSON.stringify(RECORD_SUBMAP) + "))"
}
function endRecordCode() {
  return "if hl.get_current_submap() == " + JSON.stringify(RECORD_SUBMAP) + " then hl.dispatch(hl.dsp.submap(\"reset\")) end"
}

// Unbinds it, unless another shell has bound it since.
function releaseCode(shortcut, owner) {
  return "if _G." + OWNER_GLOBAL + " == " + JSON.stringify(owner) + " then hl.unbind(" + JSON.stringify(shortcut)
    + "); _G." + OWNER_GLOBAL + " = nil end"
}

function uuid() {
  return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, function(c) {
    var r = Math.random() * 16 | 0
    return (c === "x" ? r : (r & 0x3 | 0x8)).toString(16)
  })
}
