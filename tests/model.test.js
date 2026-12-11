// node tests/model.test.js
const assert = require("assert"), fs = require("fs"), path = require("path"), vm = require("vm")
function load(name) {
  const context = {}
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, "..", name), "utf8").replace(/^\.pragma library/, ""), context)
  return context
}
const Markup = load("Markup.js"), Model = load("Model.js"), Shortcut = load("ShortcutModel.js")

// Markup from the network never becomes a tag.
assert.strictEqual(Markup.render('<img src="https://example.invalid/t">'), '&lt;img src="https://example.invalid/t"&gt;')
assert.strictEqual(Markup.render("a <b>b</b> & c"), "a &lt;b&gt;b&lt;/b&gt; &amp; c")
assert.strictEqual(Markup.render('[x](https://a.test/"onclick="y)'), '[x](https://a.test/"onclick="y)')
assert.strictEqual(Markup.render("[x](javascript:alert(1))"), "[x](javascript:alert(1))")
assert.strictEqual(Markup.render("**bold** and *ital* and ~~not~~ and `code`"), "<b>bold</b> and <i>ital</i> and <s>not</s> and code")
assert.strictEqual(Markup.render("# Title\n- one\n* two"), "<b>Title</b><br>• one<br>• two")
assert.strictEqual(Markup.render("[link](<https://a.test/?a=1&b=2>)"), '<a href="https://a.test/?a=1&amp;b=2">link</a>')
assert.strictEqual(Markup.render("2 * 3 * 4"), "2 * 3 * 4")
assert.strictEqual(Markup.render("![A bear](http://a.test/b.jpg)"), '<a href="http://a.test/b.jpg">A bear</a>')
assert.strictEqual(Markup.render("See https://a.test/?x=1&y=2", true),
  '<p style="margin-top:0px;margin-bottom:0">See <a href="https://a.test/?x=1&amp;y=2">https://a.test/?x=1&amp;y=2</a></p>')
assert.strictEqual(Markup.render("(https://a.test/wiki/A_(B)). <https://b.test/>"),
  '(<a href="https://a.test/wiki/A_(B)">https://a.test/wiki/A_(B)</a>). <a href="https://b.test/">https://b.test/</a>')
assert.strictEqual(Markup.render("`https://a.test/` [https://b.test/](https://c.test/__x__)"),
  'https://a.test/ <a href="https://c.test/__x__">https://b.test/</a>')
assert.strictEqual(Markup.render("Hi\n\n- *one*\n- two\n\n1. a\nEnd", true),
  '<p style="margin-top:0px;margin-bottom:0">Hi</p>'
  + '<ul style="margin-top:8px;margin-bottom:0;margin-left:-20px"><li style="margin-top:0px"><i>one</i></li><li style="margin-top:4px">two</li></ul>'
  + '<ol style="margin-top:8px;margin-bottom:0;margin-left:-20px"><li style="margin-top:0px">a</li></ol>'
  + '<p style="margin-top:8px;margin-bottom:0">End</p>')
assert.strictEqual(Markup.render("<p>x</p>", true), '<p style="margin-top:0px;margin-bottom:0">&lt;p&gt;x&lt;/p&gt;</p>')
assert.strictEqual(Markup.link("https://a.test/?a=1&amp;b=2"), "https://a.test/?a=1&b=2")
assert.strictEqual(Markup.link("file:///etc/passwd"), "")
assert.strictEqual(Markup.link('https://a.test/" x'), "")

const m = (id, dot) => ({id, dot, at: "2026-12-08T20:00:00Z", text: "t"})
assert.strictEqual(Model.parse("nope"), null)
assert.strictEqual(Model.parse(JSON.stringify({room: "r", member: "m; rm", items: []})), null)
const parsed = Model.parse(JSON.stringify({room: "r1", member: "m1", items: [m("a", true), {id: "b c", text: "x"}, {id: "d", text: 5}]}))
assert.strictEqual(parsed.items.length, 1)
assert.strictEqual(parsed.name, "")
const directory = "/home/u/.cache/pomartel.dot-companion/accounts/example"
const named = Model.parse(JSON.stringify({room: "r", member: "m", name: " Dac\n<b> ", avatar: directory + "/rooms/r/avatar", items: []}), directory)
assert.strictEqual(named.name, "Dac <b>")
assert.strictEqual(named.avatar, directory + "/rooms/r/avatar")
assert.strictEqual(named.pet, "")
assert.strictEqual(named.presence, null)
const present = Model.parse(JSON.stringify({room: "r", member: "m", presence: {paused: "yes", seen: "2026-12-08T23:20:22.262108Z"}, items: []})).presence
assert.strictEqual(present.paused, false)
assert.strictEqual("seen" in present, false)
assert.strictEqual(Model.parse(JSON.stringify({room: "r", member: "m", pet: "/home/u/.cache/pomartel.dot-companion/pet-fireball.webp", items: []})).pet, "/home/u/.cache/pomartel.dot-companion/pet-fireball.webp")
assert.strictEqual(Model.parse(JSON.stringify({room: "r", member: "m", pet: "/home/u/.cache/pomartel.dot-companion/pet-hoots.gaze.webp", items: []})).pet, "/home/u/.cache/pomartel.dot-companion/pet-hoots.gaze.webp")
assert.strictEqual(Model.parse(JSON.stringify({room: "r", member: "m", pet: "/home/u/.cache/pomartel.dot-companion/pet-../x.webp", items: []})).pet, "")
assert.strictEqual(Model.parse(JSON.stringify({room: "r", member: "m", name: 5, avatar: "https://x.test/pomartel.dot-companion/rooms/r/avatar", items: []})).avatar, "")
assert.strictEqual(Model.parse(JSON.stringify({room: "r", member: "m", avatar: "/etc/passwd", items: []})).avatar, "")
assert.strictEqual(Model.parse(JSON.stringify({room: "r", member: "m", items: Array.from({length: 40}, (_, i) => m("i" + i, false))})).items.length, 32)

const withFiles = Model.parse(JSON.stringify({room: "r", member: "m", items: [{id: "a", text: "", files: [
  {kind: "image", id: "f1", name: "a.png", path: directory + "/rooms/r/files/f1", w: 4, h: 2},
  {kind: "image", id: "f2", name: "b.png", path: "/etc/passwd"},
  {kind: "image", id: "f3", name: "c.png", path: directory + "/rooms/r/files/f1"},
  {kind: "link", id: "f4", name: "A", url: "https://a.test/"},
  {kind: "link", id: "f5", name: "B", url: "file:///etc/passwd"},
  {kind: "call", id: "f6", seconds: 93.4},
  {kind: "file", id: "f7", name: "a\n.pdf", url: "https://a.test/", file: "CalpicoFile_1"},
  {kind: "file", id: "f9", name: "b", file: "../x"},
  {kind: "script", id: "f8"}]}]}), directory).items[0]
assert.strictEqual(withFiles.files.map(f => f.kind + ":" + f.id).join(), "image:f1,link:f4,call:f6,file:f7,file:f9")
assert.strictEqual(withFiles.files[2].seconds, 93)
assert.strictEqual(withFiles.files[3].name, "a .pdf")
assert.strictEqual(withFiles.files[3].url, undefined)
assert.strictEqual(withFiles.files[3].file, "CalpicoFile_1")
assert.strictEqual(withFiles.files[4].file, "")
assert.notStrictEqual(withFiles.sig, "")
assert.strictEqual(Model.parse(JSON.stringify({room: "r", member: "m", items: [m("a", true)]})).items[0].sig, "")

const items = [m("a", true), m("b", false), m("c", true), m("d", true)]
assert.strictEqual(Model.notification(items, "b", false, true, []).message.id, "d")
assert.strictEqual(Model.notification(items, "d", true, false, []).message, null)
assert.strictEqual(Model.notification(items, "gone", false, true, []).message.id, "d")
assert.strictEqual(Model.notification(items, "", false, true, []).message, null)
assert.strictEqual(Model.notification(items, "", true, false, ["b"]).message.id, "d")
assert.strictEqual(Model.notification([m("a", true)], "", true, false, []).message, null)
assert.strictEqual(Model.notification(items, "", true, false, ["notYetVisible"]).message, null)
const mixed = items.concat([m("phone", false), m("elsewhere", true)])
const local = Model.notification(mixed, "b", true, false, ["b"])
assert.ok(local.prompted && !local.tracking && local.message.id === "d")
assert.strictEqual(Model.notification(mixed, "d", true, false, ["b"]).message, null)
assert.strictEqual(Model.notification(mixed, "d", false, false, ["b"]).message, null)
const all = Model.notification(mixed, "d", true, true, ["b"])
assert.ok(!all.prompted && !all.tracking && all.message.id === "elsewhere")
assert.strictEqual(Model.notificationSeconds(0, true), 0)
assert.strictEqual(Model.notificationSeconds(1, true), 8)
assert.strictEqual(Model.notificationSeconds(60, true), 30)
assert.strictEqual(Model.notificationSeconds(601, false), 600)
const script = fs.readFileSync(path.join(__dirname, "..", "dot.sh"), "utf8")
assert.ok(script.includes("\nfile_limit=" + Model.ATTACHMENT_LIMIT + "\n"))
assert.ok(script.includes("\npage_size=" + Model.PAGE_SIZE + "\n"))
for (const count of [6, 7, 10]) {
  const files = Array.from({length: count}, (_, i) => ({kind: "file", id: "f" + i}))
  const previews = Array.from({length: 4}, (_, i) => ({kind: "image", preview: true, id: "p" + i,
    path: directory + "/rooms/r/files/p" + i}))
  const input = JSON.stringify({room:"r", member:"m", items:[{id:"a", text:"", files:previews.concat(files)}]})
  const result = Model.parse(input, directory).items[0].files
  assert.strictEqual(result.filter(f => f.preview).length, 4)
  assert.strictEqual(result.filter(f => !f.preview).length, count)
  assert.strictEqual(Model.parse(input, directory + "2").items[0].files.length, count)
}

const at = (id, t, text) => ({id, dot: false, at: "2026-12-08T20:0" + t + ":00Z", text: text || "t"})
const waiting = [at("pending1", 4), at("pending2", 4), Object.assign(at("pending3", 4), {serverId:"ack"})]
const result = Model.reconcile(waiting, [at("old", 4)], [at("old", 4), at("ack", 4), at("new", 4), at("early", 1)])
assert.strictEqual(result.matched.join(), "new")
assert.strictEqual(result.pending.map(m => m.id).join(), "pending2")
assert.strictEqual(waiting.length, 3)
const store = [at("b", 2), at("c", 3)]
assert.strictEqual(Model.merge(store, [at("c", 3)], 10), store)
assert.strictEqual(Model.merge(store, [at("a", 1)], 10).map(m => m.id).join(), "a,b,c")
assert.strictEqual(Model.merge(store, [at("d", 4), at("c", 3)], 10).map(m => m.id).join(), "b,c,d")
assert.strictEqual(Model.merge(store, [at("c", 3, "edited")], 10)[1].text, "edited")
assert.strictEqual(Model.merge(store, [Object.assign(at("c", 3), {sig: "x"})], 10)[1].sig, "x")
assert.strictEqual(Model.merge(store, [at("a", 1), at("d", 4)], 3).map(m => m.id).join(), "b,c,d")
// Refresh owns only the latest page. Tombstones and omissions in that page
// disappear without dropping the earlier history loaded by scrolling.
const history = [at("a", 1), at("b", 2), at("c", 3), at("d", 4)]
const window = {oldest: history[1].at, full: true}
assert.strictEqual(Model.latest(history, {window, items: history.slice(1)}, 600), history)
assert.strictEqual(Model.latest(history, {window, items: [history[1],history[3]]}, 600).map(x => x.id).join(), "a,b,d")
assert.strictEqual(Model.latest(history, {window: {...window, deleted:["b"]}, items: [history[2],history[3]]}, 600).map(x => x.id).join(), "a,c,d")
assert.strictEqual(Model.latest(history, {window: {oldest:"",full:false}, items: []}, 600).length, 0)
// Reactions: the six only, one for the Dot then one for the user.
assert.strictEqual(JSON.stringify(Model.reactions([{emoji: "😂", mine: true}, {emoji: "🦄", mine: false}, {emoji: "👍", mine: false}, {emoji: "❤️", mine: true}])),
  '[{"emoji":"👍","mine":false},{"emoji":"😂","mine":true}]')
assert.strictEqual(Model.reactionSig(Model.withMine([{emoji: "👍", mine: false}, {emoji: "😂", mine: true}], "✅")), "👍 +✅")
assert.strictEqual(Model.reactionSig(Model.withMine([{emoji: "😂", mine: true}], "")), "")
const reacted = Model.parse(JSON.stringify({room: "r", member: "d", items: [{id: "x", text: "t", reactions: [{emoji: "‼️", mine: true}]}]}))
assert.strictEqual(reacted.items[0].rsig, "+‼️")
assert.notStrictEqual(Model.merge(reacted.items, [Object.assign({}, reacted.items[0], {rsig: ""})], 10), reacted.items)
// Anything else in the place of reactions is none.
for (const bad of [null, "👍", {emoji: "👍"}, [null, 5, {emoji: "🦄"}, {}]]) assert.strictEqual(JSON.stringify(Model.reactions(bad)), "[]")
// Only `mine: true` is the user's; the first of each counts.
assert.strictEqual(JSON.stringify(Model.reactions([{emoji: "👍", mine: "yes"}, {emoji: "❤️", mine: false}, {emoji: "✅", mine: true}, {emoji: "👎", mine: true}])),
  '[{"emoji":"👍","mine":false},{"emoji":"✅","mine":true}]')
// The user's reaction replaces theirs, never the Dot's.
assert.strictEqual(Model.reactionSig(Model.withMine([{emoji: "👍", mine: false}, {emoji: "😂", mine: true}], "❤️")), "👍 +❤️")
assert.strictEqual(Model.reactionSig(Model.withMine([{emoji: "👍", mine: false}, {emoji: "😂", mine: true}], "")), "👍")
assert.strictEqual(Model.reactionSig(Model.withMine(null, "👎")), "+👎")
assert.strictEqual(Model.reactionSig([]), "")
const unreacted = Model.parse(JSON.stringify({room: "r", member: "d", items: [{id: "x", text: "t", reactions: "👍"}]})).items[0]
assert.strictEqual(JSON.stringify(unreacted.reactions) + unreacted.rsig, "[]")
// Every one of the six has ChatGPT's picture.
for (const dir of ["", "color", "color-light"]) for (const emoji of Model.REACTIONS)
  assert.ok(fs.existsSync(path.join(__dirname, "..", "reactions", dir, Model.GLYPHS[emoji] + ".png")), dir + emoji)
// The dictation shortcut reads as Hyprland spells it, punctuation included.
assert.strictEqual(Shortcut.parse("super + .").text, "SUPER + PERIOD")
assert.strictEqual(Shortcut.parse(" shift+super period ").text, "SUPER + SHIFT + PERIOD")
assert.strictEqual(Shortcut.parse("control + alt + d").mask, 12)
assert.strictEqual(Shortcut.parse("").text, "")
assert.strictEqual(Shortcut.parse("PERIOD"), null)
assert.strictEqual(Shortcut.parse("f9").text, "F9")
assert.strictEqual(Shortcut.parse("SUPER + SUPER + D"), null)
assert.strictEqual(Shortcut.parse("SUPER + HYPER + D"), null)
// Another binding on it is a conflict; the plugin's own is not, and is
// unbound before the new one is bound.
const binds = Shortcut.bindings("bind\n\tmodmask: 64\n\tsubmap: \n\tkey: period\n\tdescription: Something else\n\n"
  + "bind\n\tmodmask: 65\n\tsubmap: \n\tkey: period\n\tdescription: Dictate to the Dot\n")
assert.strictEqual(Shortcut.conflict(binds, Shortcut.parse("SUPER + .")).description, "Something else")
assert.strictEqual(Shortcut.conflict(binds, Shortcut.parse("SUPER + SHIFT + .")), null)
assert.strictEqual(Shortcut.registerCode(binds, "SUPER + SHIFT + PERIOD", "ALT + D", "o"),
  'hl.unbind("SUPER + SHIFT + PERIOD"); hl.bind("ALT + D", hl.dsp.exec_cmd("omarchy-shell pomartel.dot-companion dictate"), '
  + '{description="Dictate to the Dot"}); _G.__dot_companion_shortcut_owner = "o"')
assert.strictEqual(Shortcut.registerCode(binds, "SUPER + SHIFT + PERIOD", "", "o"),
  'hl.unbind("SUPER + SHIFT + PERIOD"); _G.__dot_companion_shortcut_owner = "o"')
// Held, the shortcut starts on the press and stops on the release, and the
// release half is the plugin's own too.
assert.strictEqual(Shortcut.registerCode(binds, "", "SUPER + D", "o", true),
  'hl.unbind("SUPER + SHIFT + PERIOD"); o.bind_hold("SUPER + D", "Dictate to the Dot", "omarchy-shell pomartel.dot-companion dictateStart", '
  + '"Send the dictation to the Dot", "omarchy-shell pomartel.dot-companion dictateStop"); _G.__dot_companion_shortcut_owner = "o"')
const held = Shortcut.bindings("bind\n\tmodmask: 64\n\tsubmap: \n\tkey: D\n\tdescription: Send the dictation to the Dot\n")
assert.strictEqual(Shortcut.conflict(held, Shortcut.parse("SUPER + D")), null)
assert.ok(Shortcut.registerCode(held, "SUPER + D", "SUPER + D", "o", false).startsWith('hl.unbind("SUPER + D"); hl.bind("SUPER + D"'))
// Recorded from the keys: Qt's codes in Hyprland's spelling, the key under
// Shift found by its place, and a key alone or one Hyprland cannot bind refused.
const META = 0x10000000, SHIFT = 0x02000000, CTRL = 0x04000000
assert.strictEqual(JSON.stringify(Shortcut.recorded(0x01000022, META, 133)), JSON.stringify({done: false, invalid: false, text: "SUPER"}))
assert.strictEqual(JSON.stringify(Shortcut.recorded(0x2e, META, 60)), JSON.stringify({done: true, invalid: false, text: "SUPER + PERIOD"}))
assert.strictEqual(JSON.stringify(Shortcut.recorded(0x3e, META | SHIFT, 60)), JSON.stringify({done: true, invalid: false, text: "SUPER + SHIFT + PERIOD"}))
assert.strictEqual(JSON.stringify(Shortcut.recorded(0x21, CTRL | SHIFT, 10)), JSON.stringify({done: true, invalid: false, text: "CTRL + SHIFT + 1"}))
assert.strictEqual(JSON.stringify(Shortcut.recorded(0x44, 0, 40)), JSON.stringify({done: false, invalid: true, text: "D"}))
assert.strictEqual(JSON.stringify(Shortcut.recorded(0x01000035, META, 71)), JSON.stringify({done: true, invalid: false, text: "SUPER + F6"}))
assert.strictEqual(Shortcut.recorded(0xc9, META, 61).invalid, true)
assert.strictEqual(JSON.stringify(Shortcut.recorded(0x01000038, 0, 75)), JSON.stringify({done: true, invalid: false, text: "F9"}))
const catalog = code => JSON.parse(fs.readFileSync(path.join(__dirname, "../i18n", code + ".json"), "utf8"))
const en = catalog("en"), fr = catalog("fr")
for (const language of ["fr", "de", "it", "pt", "es"]) {
  const strings = catalog(language)
  assert.deepStrictEqual(Object.keys(strings).sort(), Object.keys(en).sort())
  for (const [key, value] of Object.entries(en))
    assert.deepStrictEqual(strings[key].match(/%[0-9]+/g), value.match(/%[0-9]+/g), language + ": " + key)
}
for (const key of ["busy", "signInTitle", "unreachable", "noDot", "offlineSend", "offlineFile", "fileLimit",
  "fileMissing", "fileEmpty", "fileLarge", "uploadError", "openError", "reactionError", "unconfirmed",
  "emptyMessage", "dictationStartError", "dictationStopError", "pickerError", "loadImage"])
  assert.ok(en[key] && fr[key] && en[key] !== fr[key], key)
console.log("ok")
