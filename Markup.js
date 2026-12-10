.pragma library

// Markdown from the Dot to the few tags a StyledText draws, or with `rich` to
// paragraphs and lists for a RichText, so a list item wraps under its own
// text. The text comes from the network: every tag in the result is written
// here, never passed through.
function render(text, rich) {
  var s = String(text === undefined || text === null ? "" : text)
  if (s.length > 8000) s = s.slice(0, 8000) + "…"
  s = s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
  s = s.replace(/(^|\n)[ \t]*```[^\n]*/g, "$1")
  s = s.replace(/(^|\n)([ \t]*)[-*+][ \t]+/g, rich ? "$1\u0001" : "$1$2• ")
  if (rich) s = s.replace(/(^|\n)[ \t]*\d{1,3}[.)][ \t]+/g, "$1\u0002")
  s = s.replace(/(^|\n)#{1,6}[ \t]+([^\n]+)/g, "$1<b>$2</b>")
  // An image left in the text is a link to it.
  s = s.replace(/!(\[[^\]\n]+\]\()/g, "$1")
  // A link may be written [label](<url>).
  s = s.replace(/\[([^\]\n]+)\]\((?:&lt;)?(https?:\/\/[^\s)"']+?)(?:&gt;)?\)/g, '<a href="$2">$1</a>')
  s = s.replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>")
  s = s.replace(/__([^_\n]+)__/g, "<b>$1</b>")
  s = s.replace(/(^|[^*\w])\*([^*\s][^*\n]*)\*(?![*\w])/g, "$1<i>$2</i>")
  s = s.replace(/~~([^~\n]+)~~/g, "<s>$1</s>")
  s = s.replace(/`([^`\n]+)`/g, "$1")
  s = s.replace(/^\n+|\s+$/g, "")
  return rich ? blocks(s.split("\n")) : s.replace(/\n/g, "<br>")
}

// Lines to paragraphs and lists. A blank line ends a paragraph; the space
// between blocks stands in for it.
function blocks(lines) {
  var out = [], para = [], items = [], kind = ""
  function gap() { return "margin-top:" + (out.length ? 8 : 0) + "px;" }
  function close() {
    if (para.length) out.push('<p style="' + gap() + 'margin-bottom:0">' + para.join("<br>") + "</p>")
    if (items.length) out.push("<" + kind + ' style="' + gap() + 'margin-bottom:0;margin-left:-20px">'
      + items.join("") + "</" + kind + ">")
    para = []
    items = []
  }
  lines.forEach(function(line) {
    var marker = line.charAt(0), tag = marker === "\u0001" ? "ul" : marker === "\u0002" ? "ol" : ""
    if (tag) {
      if (para.length || tag !== kind) close()
      kind = tag
      items.push('<li style="margin-top:' + (items.length ? 4 : 0) + 'px">' + line.slice(1) + "</li>")
    } else if (!line.trim()) close()
    else {
      if (items.length) close()
      para.push(line)
    }
  })
  close()
  return out.join("")
}

// The address of an activated link, or "" when it is not a web address.
function link(href) {
  var url = String(href || "").replace(/&amp;/g, "&")
  return /^https?:\/\/[^\s"'<>]+$/.test(url) ? url : ""
}
