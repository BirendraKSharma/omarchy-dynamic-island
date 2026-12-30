import QtQuick

// The date/time and live weather line shared by the compact pill and the
// expanded header, with the small amber live dot from the island design.
Item {
  id: strip

  property var island
  property bool showWeather: true

  readonly property string weatherPart: showWeather && island && island.weatherFeed
    ? island.weatherFeed.inlineWeather : ""
  readonly property string text: island ? island.clockText + (weatherPart !== "" ? "  " + weatherPart : "") : ""
  readonly property bool weatherReady: showWeather && island && island.weatherFeed && island.weatherFeed.ready

  implicitWidth: row.implicitWidth
  implicitHeight: 24

  Row {
    id: row
    anchors.centerIn: parent
    spacing: 9

    Label {
      anchors.verticalCenter: parent.verticalCenter
      text: strip.text
      font.pixelSize: 14
      strong: true
      tabular: true
      letterSpacing: 0.35
      color: Theme.fg
      Accessible.ignored: true
    }
    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: 6
      height: 6
      radius: 3
      color: Theme.orange
      Accessible.ignored: true
    }
  }

  Accessible.role: Accessible.StaticText
  Accessible.name: strip.text + (strip.weatherReady ? " · " + I18n.t("Hava durumu") : "")
}
