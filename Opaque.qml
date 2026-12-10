import QtQuick

// Finds the part of an image that is drawn, its transparent edges left out:
// avatars and pets leave more or less room around themselves. It reads a
// copy of `area`, the whole image when empty, 128 pixels across, and gives `bounds` as
// fractions of it.
Canvas {
  id: root

  property url source: ""
  property rect area: Qt.rect(0, 0, 0, 0)
  property rect bounds: Qt.rect(0, 0, 1, 1)
  property bool measured: false
  readonly property url measuring: available ? source : ""

  // Painted, but never seen.
  opacity: 0
  // As many device pixels as it reads: 128 across.
  readonly property real ratio: Screen.devicePixelRatio || 1
  readonly property int across: 128
  readonly property int down: area.width > 0 ? Math.max(1, Math.round(across * area.height / area.width)) : across
  width: Math.ceil(across / ratio)
  height: Math.ceil(down / ratio)

  onMeasuringChanged: {
    measured = false
    bounds = Qt.rect(0, 0, 1, 1)
    if (String(measuring) === "") return
    if (isImageLoaded(measuring)) requestPaint()
    else loadImage(measuring)
  }
  onImageLoaded: requestPaint()
  onAreaChanged: requestPaint()
  onRatioChanged: requestPaint()

  onPaint: function() {
    var url = measuring
    if (String(url) === "" || !isImageLoaded(url)) return
    var ctx = getContext("2d")
    ctx.reset()
    ctx.clearRect(0, 0, width, height)
    // The canvas holds a pixel per device pixel, and getImageData reads them
    // as they are, whatever the screen's scale.
    var w = across, h = down
    if (area.width > 0)
      ctx.drawImage(url, area.x, area.y, area.width, area.height, 0, 0, w / ratio, h / ratio)
    else
      ctx.drawImage(url, 0, 0, w / ratio, h / ratio)
    var data = ctx.getImageData(0, 0, w, h).data
    var top = h, bottom = -1, left = w, right = -1
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (data[(y * w + x) * 4 + 3] < 128) continue
        if (y < top) top = y
        bottom = y
        if (x < left) left = x
        if (x > right) right = x
      }
    }
    bounds = bottom < 0 ? Qt.rect(0, 0, 1, 1)
      : Qt.rect(left / w, top / h, (right + 1 - left) / w, (bottom + 1 - top) / h)
    measured = true
  }
}
