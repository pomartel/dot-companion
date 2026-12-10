import QtQuick

// Finds the part of an image that is drawn, its transparent edges left out:
// avatars and pets leave more or less room around themselves. It reads a
// small copy of `area`, the whole image when empty, and gives `bounds` as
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
  width: 64
  height: area.width > 0 ? Math.max(1, Math.round(64 * area.height / area.width)) : 64

  onMeasuringChanged: {
    measured = false
    bounds = Qt.rect(0, 0, 1, 1)
    if (String(measuring) === "") return
    if (isImageLoaded(measuring)) requestPaint()
    else loadImage(measuring)
  }
  onImageLoaded: requestPaint()
  onAreaChanged: requestPaint()

  onPaint: function() {
    var url = measuring
    if (String(url) === "" || !isImageLoaded(url)) return
    var ctx = getContext("2d")
    ctx.reset()
    ctx.clearRect(0, 0, width, height)
    if (area.width > 0)
      ctx.drawImage(url, area.x, area.y, area.width, area.height, 0, 0, width, height)
    else
      ctx.drawImage(url, 0, 0, width, height)
    var data = ctx.getImageData(0, 0, width, height).data
    var top = height, bottom = -1, left = width, right = -1
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (data[(y * width + x) * 4 + 3] <= 32) continue
        if (y < top) top = y
        bottom = y
        if (x < left) left = x
        if (x > right) right = x
      }
    }
    bounds = bottom < 0 ? Qt.rect(0, 0, 1, 1)
      : Qt.rect(left / width, top / height, (right + 1 - left) / width, (bottom + 1 - top) / height)
    measured = true
  }
}
