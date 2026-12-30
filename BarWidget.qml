import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "components"
import "pages"

BarWidget {
  id: root
  moduleName: "crsstha.islandbar"

  property bool popupOpen: false
  readonly property bool opened: popupOpen
  readonly property bool verticalBar: bar ? bar.vertical : false
  readonly property color ink: bar ? bar.barForeground : Commons.Color.foreground

  function luminance(c) {
    return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
  }

  function close() {
    if (core.mode === "expanded" || core.hostPopupOpen) core.collapse()
    else popupOpen = false
  }

  function closeForPopoutSwitch() {
    close()
  }

  function open() {
    openPopup(core.defaultPage())
  }

  function openPopup(pageName) {
    var page = pageName || core.defaultPage()
    if (core.pages.indexOf(page) === -1) page = "home"
    if (popupOpen) {
      if (core.page !== page) core.setPage(page)
    } else {
      core.openPage(page, "pointer")
    }
  }

  function togglePopup() {
    if (popupOpen || core.mode === "expanded") close()
    else open()
  }

  // Keep the core in step with the popup even when the property is set from
  // outside (preview tooling, a shell restore, or a test).
  onPopupOpenChanged: {
    if (popupOpen && core.mode !== "expanded") core.openPage(core.page, "pointer")
  }

  visible: true
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  TextMetrics {
    id: statusMetrics
    font.family: root.bar ? root.bar.fontFamily : Style.font.family
    font.pixelSize: 14
    font.weight: Font.DemiBold
    text: core.clockText + (core.weatherFeed && core.weatherFeed.inlineWeather !== "" ? "  " + core.weatherFeed.inlineWeather : "")
  }

  readonly property bool idleBare: core.primary === "idle" && !core.cfg("idleClock")

  readonly property int pillWidth: {
    if (verticalBar) return bar ? bar.barSize : 30
    switch (core.primary) {
      case "music": return 62
      case "agent": return core.splitIsland ? 320 : 214
      case "timer": return 92
      case "recording": return 86
      case "shelf": return 100
      default: return core.cfg("idleClock") ? Math.max(88, Math.ceil(statusMetrics.advanceWidth) + 42) : 42
    }
  }

  readonly property string tooltip: {
    switch (core.primary) {
      case "music": return core.music.title
        ? (core.music.artist ? core.music.title + " — " + core.music.artist : core.music.title)
        : I18n.t("Müzik")
      case "agent": {
        var s = core.agents.focusSession
        var p = core.profile(s ? s.agent : core.agentId)
        return p.name + " · " + core.agents.look(s).label
      }
      case "timer": return (core.timer.label || I18n.t("Zamanlayıcı")) + " · " + core.timer.display
      case "recording": return I18n.t("Ekran kaydı")
      case "shelf": return I18n.t("Raf") + " · " + I18n.count(core.shelf.count, "item")
      default: return I18n.t("Dinamik Ada")
    }
  }

  IslandCore {
    id: core
    hostBarHeight: root.bar ? root.barSize : 28
    hostScreen: root.QsWindow && root.QsWindow.window ? root.QsWindow.window.screen
      : (Quickshell.screens && Quickshell.screens.length ? Quickshell.screens[0] : null)
    hostLight: root.luminance(Commons.Color.popups.background) > 0.55
    hostBackground: Commons.Color.popups.background
    hostForeground: root.bar ? root.bar.barForeground : Commons.Color.foreground
    hostFont: root.bar ? root.bar.fontFamily : Style.font.family
    hostPopupOpen: root.popupOpen
  }

  Connections {
    target: core
    function onPopupOpenRequested(name) { root.popupOpen = true }
    function onPopupCloseRequested() { root.popupOpen = false }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    fixedWidth: root.verticalBar ? (root.bar ? root.bar.barSize : 30) : root.pillWidth
    tooltipText: root.tooltip
    Accessible.role: Accessible.Button
    Accessible.name: root.tooltip
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.togglePopup()
      else if (mouseButton === Qt.RightButton) root.openPopup("home")
      else if (mouseButton === Qt.MiddleButton) {
        if (core.primary === "music") core.music.togglePlaying()
        else root.togglePopup()
      }
    }
    onWheelMoved: function(delta) {
      if (root.popupOpen) {
        core.cyclePage(delta > 0 ? -1 : 1)
      } else if (core.primary === "music") {
        if (delta > 0) core.music.previous()
        else core.music.next()
      }
    }

    Rectangle {
      id: pill
      anchors.centerIn: parent
      visible: root.verticalBar || !root.idleBare
      width: root.verticalBar ? Math.min(parent.width - 4, Math.max(22, core.compactH)) : parent.width - 2
      height: Math.min(parent.height - 4, Math.max(20, core.compactH))
      radius: height / 2
      color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, root.popupOpen ? 0.14 : 0.07)
      border.width: 1
      border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, root.popupOpen ? 0.18 : 0.10)
    }

    Item {
      id: compact
      anchors.centerIn: parent
      width: pill.width
      height: pill.height
      clip: true

      CompactView {
        anchors.fill: parent
        island: core
        shown: true
      }
    }

    DropArea {
      anchors.fill: parent
      keys: ["text/uri-list"]
      onEntered: drag => {
        if (!drag.hasUrls) { drag.accepted = false; return }
        core.dragHover = true
        drag.accepted = true
      }
      onExited: core.dragHover = false
      onDropped: drop => {
        core.dragHover = false
        var n = core.shelf.addUrls(drop.urls)
        if (n > 0) {
          drop.acceptProposedAction()
          root.openPopup("shelf")
        }
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(core.page === "home" || core.page === "weather" ? 640 : Math.max(360, Math.min(core.expandedW, 520)))
    contentHeight: popup.fittedContentHeight(sheet.implicitHeight)

    Item {
      id: sheet
      width: parent.width
      implicitHeight: height

      readonly property bool chromeVisible: core.page !== "permission"
      readonly property int chrome: chromeVisible ? 80 : 0
      height: chrome + pageStack.currentHeight + 10

      Shortcut {
        sequence: "Escape"
        enabled: root.popupOpen
        onActivated: root.close()
      }

      StatusStrip {
        id: statusHeader
        anchors.top: parent.top
        anchors.topMargin: 6
        anchors.horizontalCenter: parent.horizontalCenter
        visible: sheet.chromeVisible
        island: core
      }

      Rectangle {
        id: headerRule
        anchors.top: parent.top
        anchors.topMargin: 35
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - 28
        height: 1
        color: Theme.hairline
        visible: sheet.chromeVisible
      }

      TabStrip {
        id: tabs
        anchors.top: parent.top
        anchors.topMargin: 38
        x: Math.round((parent.width - width) / 2)
        width: parent.width
        height: 34
        island: core
        shown: root.popupOpen && sheet.chromeVisible
      }

      Item {
        id: pageStack
        anchors.top: parent.top
        anchors.topMargin: sheet.chrome
        x: Math.round((parent.width - width) / 2)
        width: parent.width
        height: currentHeight

        readonly property bool open: root.popupOpen
        readonly property int currentHeight: {
          switch (core.page) {
            case "music": return musicPage.implicitHeight
            case "calendar": return calendarPage.implicitHeight
            case "agent": return agentPage.implicitHeight
            case "permission": return permissionPage.implicitHeight
            case "timer": return timerPage.implicitHeight
            case "shelf": return shelfPage.implicitHeight
            case "weather": return weatherPage.implicitHeight
            default: return homePage.implicitHeight
          }
        }

        HomePage { slide: core.pageSlide; id: homePage; island: core; width: parent.width; shown: pageStack.open && core.page === "home" }
        MusicPage { slide: core.pageSlide; id: musicPage; island: core; width: parent.width; shown: pageStack.open && core.page === "music" }
        CalendarPage { slide: core.pageSlide; id: calendarPage; island: core; width: parent.width; shown: pageStack.open && core.page === "calendar" }
        AgentPage { slide: core.pageSlide; id: agentPage; island: core; width: parent.width; shown: pageStack.open && core.page === "agent" }
        PermissionPage { slide: core.pageSlide; id: permissionPage; island: core; width: parent.width; shown: pageStack.open && core.page === "permission" }
        TimerPage { slide: core.pageSlide; id: timerPage; island: core; width: parent.width; shown: pageStack.open && core.page === "timer" }
        ShelfPage { slide: core.pageSlide; id: shelfPage; island: core; width: parent.width; shown: pageStack.open && core.page === "shelf" }
        WeatherPage { slide: core.pageSlide; id: weatherPage; island: core; width: parent.width; shown: pageStack.open && core.page === "weather" }
      }
    }
  }
}
