import QtQuick
import "../components"

// Page switcher across the top of the open island: plain labels on the
// island surface (the selected one bright, the rest secondary), with the
// shell restart and close buttons at the far right.
Page {
  id: strip

  property var island
  height: 34

  readonly property var meta: ({
    home:     { name: I18n.t("Ana") },
    music:    { name: I18n.t("Müzik") },
    calendar: { name: I18n.t("Takvim") },
    agent:    { name: "AI" },
    timer:    { name: I18n.t("Sayaç") },
    shelf:    { name: I18n.t("Raf") },
    weather:  { name: I18n.t("Hava") }
  })
  readonly property var names: ({
    home: I18n.t("Ana sayfa"), music: I18n.t("Müzik"), calendar: I18n.t("Takvim"),
    agent: "AI" + (island.runningAgents.length ? ": " + island.runningAgents.map(id => island.profile(id).product).join(", ") : ""),
    timer: I18n.t("Zamanlayıcı"), shelf: I18n.t("Raf"), weather: I18n.t("Hava durumu")
  })
  readonly property var labels: island.pages.map(k => meta[k] ? meta[k].name : k)

  readonly property int endW: 68
  readonly property int sideMargin: 16
  readonly property int availW: Math.max(40, width - endW - sideMargin - 12)
  readonly property int totalChars: {
    var n = 0
    for (var i = 0; i < labels.length; i++) n += String(labels[i]).length
    return n
  }
  TextMetrics {
    id: charMetrics
    font.family: Theme.font
    font.pixelSize: 14
    font.weight: Font.DemiBold
    text: "M"
  }
  function spacingFor(size) { return size >= 14 ? 22 : size === 13 ? 18 : 14 }
  readonly property int fontSize: {
    var sizes = [14, 13, 12, 11]
    for (var i = 0; i < sizes.length; i++) {
      var s = sizes[i]
      var w = totalChars * charMetrics.advanceWidth * (s / 14) + Math.max(0, labels.length - 1) * spacingFor(s)
      if (w <= availW) return s
    }
    return 11
  }
  readonly property real spacing: spacingFor(fontSize)

  Accessible.role: Accessible.PageTabList

  Row {
    id: tabRow
    x: strip.sideMargin
    width: strip.availW
    height: strip.height
    spacing: strip.spacing
    clip: true

    Repeater {
      model: strip.island.pages
      delegate: Item {
        id: tab
        required property string modelData
        readonly property string key: modelData
        readonly property bool current: strip.island.page === key
        readonly property var info: strip.meta[key] || { name: key }
        width: Math.ceil(tabLabel.implicitWidth)
        height: strip.height
        activeFocusOnTab: true

        Accessible.role: Accessible.PageTab
        Accessible.name: strip.names[key] || key
        Accessible.selected: current
        Accessible.onPressAction: strip.island.setPage(key)
        Keys.onPressed: event => {
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            strip.island.setPage(key)
            event.accepted = true
          }
        }

        Label {
          id: tabLabel
          anchors.verticalCenter: parent.verticalCenter
          text: tab.info.name
          font.pixelSize: strip.fontSize
          letterSpacing: 0.2
          strong: tab.current || tabMouse.containsMouse
          color: tab.current ? Theme.fg : tabMouse.containsMouse ? Theme.fg : Theme.secondary
          Behavior on color { ColorAnimation { duration: Theme.ms(140) } }
        }

        Rectangle {
          anchors.fill: parent
          anchors.margins: -4
          radius: 8
          color: "transparent"
          border.color: Theme.focusRing
          border.width: 2
          visible: tab.activeFocus
        }

        // Pending permissions / shelf count.
        Rectangle {
          readonly property int n: tab.key === "agent" ? strip.island.agents.pending.length : tab.key === "shelf" ? strip.island.shelf.count : 0
          visible: n > 0 && !tab.current
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.rightMargin: -8
          anchors.topMargin: -2
          width: Math.max(15, badgeLabel.implicitWidth + 6)
          height: 15
          radius: 7.5
          color: tab.key === "agent" ? strip.island.agentColor : Theme.blue
          Label {
            id: badgeLabel
            anchors.centerIn: parent
            text: parent.n
            font.pixelSize: 9
            strong: true
            color: Theme.onTint
          }
        }

        MouseArea {
          id: tabMouse
          anchors.fill: parent
          anchors.margins: -3
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: strip.island.setPage(tab.key)
        }
      }
    }
  }

  Row {
    anchors.right: parent.right
    anchors.rightMargin: 6
    anchors.verticalCenter: parent.verticalCenter
    spacing: 0

    // Restart: click restarts the Omarchy shell (bar and island reload);
    // right-click only clears a stuck island.
    IslandButton {
      size: 32
      icon: "restart"
      iconSize: 16
      filled: false
      tint: Theme.secondary
      accessibleName: I18n.t("Omarchy kabuğunu yeniden başlat")
      hint: I18n.t("Sağ tık: yalnızca adayı yenile")
      onClicked: strip.island.restartShell()
      onRightClicked: strip.island.resetIsland()
    }
    IslandButton {
      size: 32
      icon: "chevron-up"
      iconSize: 18
      filled: false
      tint: Theme.secondary
      accessibleName: I18n.t("Adayı kapat")
      hint: "Esc"
      onClicked: strip.island.collapse()
    }
  }
}
