import QtQuick
import Quickshell.Io
import qs.Commons as Commons

// The plugin's strings: in `language` when the widget is set up with one, in
// Omarchy's language otherwise. A string the chosen language lacks is taken
// from Omarchy's language, then from English.
Item {
  id: root

  // A catalog's code, as "fr" or "pt-BR"; "" follows Omarchy.
  property string language: ""
  readonly property string code: /^[a-z]{2,3}(-[A-Za-z]{2,4})?$/.test(language) ? language : ""
  readonly property url directory: Qt.resolvedUrl("i18n")
  readonly property var chosen: {
    if (code === "") return ({})
    try {
      var parsed = JSON.parse(catalog.text() || "{}")
      return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : ({})
    } catch (e) {
      return ({})
    }
  }

  function t(key) {
    var value = chosen[key]
    return typeof value === "string" && value.length > 0 ? value : fallback.t(key)
  }

  function error(key) {
    var parts = key.split(" ")
    var message = t(parts[0])
    return parts.length > 1 ? message.arg(parts[1]) : message
  }

  Commons.Translations { id: fallback; directory: root.directory }

  FileView {
    id: catalog
    path: root.code !== "" ? String(root.directory).replace(/^file:\/\//, "") + "/" + root.code + ".json" : ""
    watchChanges: true
    onFileChanged: reload()
    blockLoading: true
    printErrors: false
  }
}
