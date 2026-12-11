.pragma library

// Markdown from the Dot to the few tags a StyledText draws, or with `rich` to
// paragraphs and lists for a RichText, so a list item wraps under its own
// text. The text comes from the network: every tag in the result is written
// here, never passed through.
function render(text, rich) {
  var s = String(text === undefined || text === null ? "" : text)
  if (s.length > 8000) s = s.slice(0, 8000) + "…"
  s = s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\0/g, "�")
  s = s.replace(/(^|\n)[ \t]*```[^\n]*/g, "$1")
  s = s.replace(/(^|\n)([ \t]*)[-*+][ \t]+/g, rich ? "$1\u0001" : "$1$2• ")
  if (rich) s = s.replace(/(^|\n)[ \t]*\d{1,3}[.)][ \t]+/g, "$1\u0002")
  s = s.replace(/(^|\n)#{1,6}[ \t]+([^\n]+)/g, "$1<b>$2</b>")
  // An image left in the text is a link to it.
  s = s.replace(/!(\[[^\]\n]+\]\()/g, "$1")
  var links = []
  // Hold the addresses out of reach of emphasis and inline-code formatting.
  // An address can be a Markdown link, an autolink or part of a sentence.
  s = s.replace(/`[^`\n]+`|\[([^\]\n]+)\]\((?:&lt;)?(https?:\/\/[^\s)"']+?)(?:&gt;)?\)|&lt;(https?:\/\/(?:(?!&gt;)[^\s"'])+)&gt;|(^|[\s>(\u0001\u0002])(https?:\/\/(?:(?!&(?:lt|gt);)[^\s<>"'`])+)/gi,
    function(match, label, markdownUrl, angleUrl, prefix, bareUrl, offset, source) {
      if (match.charAt(0) === "`" || (prefix === "(" && source.charAt(offset - 1) === "]")) return match
      var address = markdownUrl || angleUrl || bareAddress(bareUrl)
      if (!link(address) || address.length <= address.indexOf("://") + 3) return match
      var marker = "\0" + links.length + "\0"
      links.push({address: address, label: label})
      return (prefix || "") + marker + (bareUrl ? bareUrl.slice(address.length) : "")
    })
  s = inline(s).replace(/\0(\d+)\0/g, function(_, index) {
    var item = links[index]
    return '<a href="' + item.address + '">' + (item.label ? inline(item.label) : item.address) + '</a>'
  })
  s = s.replace(/^\n+|\s+$/g, "")
  return rich ? blocks(s.split("\n")) : s.replace(/\n/g, "<br>")
}

function inline(s) {
  s = s.replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>")
  s = s.replace(/__([^_\n]+)__/g, "<b>$1</b>")
  s = s.replace(/(^|[^*\w])\*([^*\s][^*\n]*)\*(?![*\w])/g, "$1<i>$2</i>")
  s = s.replace(/~~([^~\n]+)~~/g, "<s>$1</s>")
  return s.replace(/`([^`\n]+)`/g, "$1")
}

function bareAddress(url) {
  var parentheses = 0, brackets = 0
  for (var i = 0; i < url.length; i++) {
    if (url[i] === "(") parentheses++
    else if (url[i] === ")") parentheses--
    else if (url[i] === "[") brackets++
    else if (url[i] === "]") brackets--
  }
  // Keep balanced parentheses and brackets in the address.
  var end = url.length
  while (end > 0) {
    var last = url[end - 1]
    if (last === ")" && parentheses < 0) parentheses++
    else if (last === "]" && brackets < 0) brackets++
    else if (".,!?;:".indexOf(last) < 0 || (last === ";" && url.slice(end - 5, end) === "&amp;")) break
    end--
  }
  return url.slice(0, end)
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
  return /^https?:\/\/[^\s"'<>]+$/i.test(url) ? url : ""
}
