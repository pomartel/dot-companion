.pragma library

// Markdown from the Dot to the few tags a StyledText draws. The text comes
// from the network: every tag in the result is written here, never passed
// through.
function render(text) {
  var s = String(text === undefined || text === null ? "" : text)
  if (s.length > 8000) s = s.slice(0, 8000) + "…"
  s = s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
  s = s.replace(/(^|\n)[ \t]*```[^\n]*/g, "$1")
  s = s.replace(/(^|\n)([ \t]*)[-*+][ \t]+/g, "$1$2• ")
  s = s.replace(/(^|\n)#{1,6}[ \t]+([^\n]+)/g, "$1<b>$2</b>")
  // A link may be written [label](<url>).
  s = s.replace(/\[([^\]\n]+)\]\((?:&lt;)?(https?:\/\/[^\s)"']+?)(?:&gt;)?\)/g, '<a href="$2">$1</a>')
  s = s.replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>")
  s = s.replace(/__([^_\n]+)__/g, "<b>$1</b>")
  s = s.replace(/(^|[^*\w])\*([^*\s][^*\n]*)\*(?![*\w])/g, "$1<i>$2</i>")
  s = s.replace(/~~([^~\n]+)~~/g, "<s>$1</s>")
  s = s.replace(/`([^`\n]+)`/g, "$1")
  return s.replace(/^\n+|\s+$/g, "").replace(/\n/g, "<br>")
}

// The address of an activated link, or "" when it is not a web address.
function link(href) {
  var url = String(href || "").replace(/&amp;/g, "&")
  return /^https?:\/\/[^\s"'<>]+$/.test(url) ? url : ""
}
