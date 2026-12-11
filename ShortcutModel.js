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
var KEY = /^(?:[A-Z0-9]|F(?:[1-9]|[12][0-9]|3[0-5])|SPACE|RETURN|TAB|INSERT|DELETE|HOME|END|PAGE_UP|PAGE_DOWN|PERIOD|COMMA|SLASH|SEMICOLON|APOSTROPHE|GRAVE|MINUS|EQUAL|BRACKETLEFT|BRACKETRIGHT|BACKSLASH)$/

// "super + ." as { text: "SUPER + PERIOD", mask, key }; "" as no shortcut;
// null when it is not modifiers and one key.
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
  if (!mask) return null
  var mods = ["SUPER", "CTRL", "ALT", "SHIFT"].filter(function(m) { return seen[m] })
  return { text: mods.concat([key]).join(" + "), mask: mask, key: key }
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
