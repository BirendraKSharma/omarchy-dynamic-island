import QtQuick

Text {
  property bool tabular: false
  property bool strong: false
  property real letterSpacing: 0

  renderType: Text.NativeRendering
  textFormat: Text.PlainText
  font.family: Theme.font
  font.pixelSize: 14
  font.weight: strong ? Font.DemiBold : Font.Normal
  font.features: tabular ? { "tnum": 1 } : ({})
  font.letterSpacing: letterSpacing
  color: Theme.fg
  elide: Text.ElideRight
  verticalAlignment: Text.AlignVCenter
  maximumLineCount: 1
}
