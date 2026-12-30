import QtQuick
import Quickshell
import Quickshell.Io
import "../components"

// Home: the big rolling clock and date, an idle-clock switch, real
// notifications (Omarchy's notification service) and a compact now-playing /
// timer card. Battery and the language/theme controls were removed to keep
// the page quiet; launch shortcuts stay in the ShortcutDeck below.
Page {
  id: page

  property var island
  implicitHeight: pickerOpen ? Math.max(col.implicitHeight + 8, 420) : col.implicitHeight + 8

  property bool pickerOpen: false

  property real dateSpacing: 2
  NumberAnimation {
    id: dateIn
    target: page; property: "dateSpacing"
    from: Theme.reduceMotion ? 2 : 6; to: 2
    duration: Theme.ms(700)
    easing.type: Easing.OutCubic
  }

  // ---- clock: one rolling slot per character.
  TextMetrics {
    id: digitMetrics
    font.family: Theme.clockFont
    font.pixelSize: page.clockSize
    font.weight: Font.ExtraLight
    font.variableAxes: ({ "wght": 220 })
    text: "0"
  }
  FontMetrics { id: clockFontMetrics; font: digitMetrics.font }
  readonly property int clockSize: 170
  readonly property real digitTop: clockFontMetrics.ascent + digitMetrics.tightBoundingRect.y
  readonly property real digitH: digitMetrics.tightBoundingRect.height

  component Glyph: Text {
    font: digitMetrics.font
    color: Theme.fg
    textFormat: Text.PlainText
    renderType: Text.QtRendering
  }
  component Roll: Item {
    id: roll
    property string ch: ""
    property int order: 0
    readonly property bool dot: ch === "." || ch === ":"
    TextMetrics { id: own; font: digitMetrics.font; text: roll.cur }
    width: Math.ceil(own.advanceWidth)
    Behavior on width {
      enabled: !Theme.reduceMotion
      NumberAnimation { duration: Theme.ms(420); easing.type: Easing.OutCubic }
    }
    height: Math.ceil(page.digitH) + 2
    clip: true
    property string cur: ""
    property string prev: ""
    property real p: 1
    onChChanged: {
      prev = cur
      cur = ch
      if (prev !== "" && prev !== cur && !Theme.reduceMotion) { p = 0; rollAnim.restart() } else p = 1
    }
    function replay() {
      if (Theme.reduceMotion || dot) return
      prev = ""
      p = 0
      rollAnim.restart()
    }
    SequentialAnimation on opacity {
      running: roll.dot && page.shown && !Theme.reduceMotion
      loops: Animation.Infinite
      onRunningChanged: if (!running) roll.opacity = 1
      NumberAnimation { to: 0.3; duration: 500; easing.type: Easing.InOutSine }
      NumberAnimation { to: 1; duration: 500; easing.type: Easing.InOutSine }
    }
    SequentialAnimation {
      id: rollAnim
      PauseAnimation { duration: roll.order * 55 }
      NumberAnimation { target: roll; property: "p"; from: 0; to: 1; duration: Theme.ms(620); easing.type: Easing.OutBack; easing.overshoot: 0.9 }
    }
    Glyph {
      text: roll.prev
      y: -page.digitTop + 1 - roll.height * roll.p
      opacity: 1 - roll.p
    }
    Glyph {
      text: roll.cur
      y: -page.digitTop + 1 + roll.height * (1 - roll.p)
      opacity: Math.min(1, roll.p * 1.5)
    }
  }

  function intro() {
    for (var i = 0; i < clockRow.children.length; i++) {
      var c = clockRow.children[i]
      if (c.replay) c.replay()
    }
    dateIn.restart()
  }
  Connections {
    target: page
    function onShownChanged() { if (page.shown) page.intro() }
  }

  // ---- notifications: Omarchy's notification service writes its state under
  // ~/.local/state/omarchy/notifications; watch live.json and quiet.json.
  readonly property string notificationDir: island.home + "/.local/state/omarchy/notifications"
  property var liveNotifications: []
  property bool dnd: false
  property double clockTick: Date.now() / 1000

  Timer {
    interval: 30000
    repeat: true
    running: page.liveNotifications.length > 0
    onTriggered: page.clockTick = Date.now() / 1000
  }

  function fileText(file) {
    try {
      if (typeof file.text === "function") return String(file.text())
      if (typeof file.text === "string") return file.text
    } catch (e) {}
    return ""
  }

  function parseActions(raw) {
    if (typeof raw !== "string" || raw.trim() === "") return []
    try {
      var list = JSON.parse(raw)
      if (!Array.isArray(list)) return []
      var out = []
      for (var i = 0; i < list.length; i++) {
        var a = list[i]
        if (!a || typeof a.label !== "string" || !Array.isArray(a.argv) || a.argv.length === 0) continue
        out.push({ label: a.label, argv: a.argv.map(String) })
      }
      return out.slice(0, 1)
    } catch (e) { return [] }
  }

  function parseNotifications(raw) {
    try {
      var list = JSON.parse(String(raw || "[]"))
      if (!Array.isArray(list)) return []
      var out = []
      for (var i = list.length - 1; i >= 0 && out.length < 3; i--) {
        var n = list[i]
        if (!n || typeof n !== "object") continue
        out.push({
          key: String(n.key || i),
          app: String(n.app || n.source || ""),
          summary: String(n.summary || ""),
          body: String(n.body || n.rawBody || ""),
          ts: Number(n.ts) || 0,
          actions: page.parseActions(n.execActions)
        })
      }
      return out
    } catch (e) { return [] }
  }

  function relativeTime(ts) {
    var diff = Math.max(0, page.clockTick - ts)
    if (diff < 60) return I18n.t("az önce")
    if (diff < 3600) return I18n.t("%1 dk önce").arg(Math.floor(diff / 60))
    return I18n.t("%1 sa önce").arg(Math.floor(diff / 3600))
  }

  function toggleDnd() {
    page.dnd = !page.dnd
    Quickshell.execDetached(["omarchy-shell", "-q", "notifications", "toggleDnd"])
  }
  function dismissNotification(n) {
    Quickshell.execDetached(["omarchy-shell", "-q", "notifications", "dismiss", String(n.summary || "")])
  }
  function clearNotifications() {
    Quickshell.execDetached(["omarchy-shell", "-q", "notifications", "dismissAll"])
  }
  function runNotificationAction(n, action) {
    Quickshell.execDetached(action.argv)
    Quickshell.execDetached(["omarchy-shell", "-q", "notifications", "dismiss", String(n.summary || "")])
  }

  FileView {
    id: liveFile
    path: page.notificationDir + "/live.json"
    watchChanges: true
    printErrors: false
    onLoaded: page.liveNotifications = page.parseNotifications(page.fileText(liveFile))
    onLoadFailed: page.liveNotifications = []
    onFileChanged: reload()
  }
  FileView {
    id: quietFile
    path: page.notificationDir + "/quiet.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      try {
        var parsed = JSON.parse(page.fileText(quietFile))
        page.dnd = parsed && parsed.dnd === true
      } catch (e) { page.dnd = false }
    }
    onLoadFailed: page.dnd = false
    onFileChanged: reload()
  }

  readonly property bool hasMusic: island.music && island.music.available && island.music.title !== ""
  readonly property bool hasTimer: island.timer && island.timer.active

  Column {
    id: col
    width: parent.width
    spacing: 10

    // ---- clock and date
    Item {
      width: parent.width
      height: leftCol.height

      Column {
        id: leftCol
        spacing: 2
        Row {
          id: clockRow
          x: 2
          readonly property bool twelve: /h/.test(String(island.cfg("clockFormat"))) && !/H/.test(String(island.cfg("clockFormat")))
          readonly property string text: Qt.locale(island.localeName).toString(new Date(island.nowMs), twelve ? "h.mm" : "HH.mm")
          Repeater {
            model: clockRow.text.length
            delegate: Roll {
              required property int index
              ch: clockRow.text.charAt(index)
              order: index
            }
          }
          Accessible.role: Accessible.StaticText
          Accessible.name: clockRow.text
        }
        Text {
          id: dateText
          x: 6
          readonly property string raw: Qt.locale(island.localeName).toString(new Date(island.nowMs), I18n.t("dddd, d MMMM"))
          text: (I18n.lang === "tr" ? raw.split("i").join("İ") : raw).toUpperCase()
          textFormat: Text.PlainText
          font.family: Theme.font
          font.pixelSize: 13
          font.weight: Font.Medium
          font.letterSpacing: page.dateSpacing
          renderType: Text.NativeRendering
          color: Theme.ink(Theme.light ? 0.82 : 0.86)
        }
      }
    }

    // ---- quiet controls: DND, idle clock, shortcut manage
    Item {
      width: parent.width
      height: 30

      Rectangle {
        id: dndChip
        anchors.left: parent.left
        width: dndRow.implicitWidth + 20
        height: 30
        radius: height / 2
        color: dndMouse.pressed ? Theme.fillPressed : dndMouse.containsMouse ? Theme.fillHover : page.dnd ? Theme.fillHover : "transparent"
        border.width: 1
        border.color: page.dnd ? Theme.blue : Theme.hairline
        Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
        Behavior on border.color { ColorAnimation { duration: Theme.ms(120) } }

        Row {
          id: dndRow
          anchors.centerIn: parent
          spacing: 7
          Icon {
            anchors.verticalCenter: parent.verticalCenter
            name: "moon"
            size: 14
            color: page.dnd ? Theme.blue : Theme.secondary
          }
          Label {
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("Rahatsız etme")
            font.pixelSize: 12
            strong: page.dnd
            color: page.dnd ? Theme.fg : Theme.secondary
          }
        }
        MouseArea {
          id: dndMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: page.toggleDnd()
        }
        Accessible.role: Accessible.CheckBox
        Accessible.name: I18n.t("Rahatsız etme")
        Accessible.checked: page.dnd
        Accessible.onPressAction: page.toggleDnd()
      }

      Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12

        // Idle clock switch: the bar clock at rest, or a small island mark.
        Rectangle {
          id: idleChip
          readonly property bool on: island.cfg("idleClock") !== false
          anchors.verticalCenter: parent.verticalCenter
          width: idleRow.implicitWidth + 20
          height: 30
          radius: height / 2
          color: idleMouse.pressed ? Theme.fillPressed : idleMouse.containsMouse ? Theme.fillHover : "transparent"
          border.width: 1
          border.color: idleMouse.containsMouse ? Theme.ink(0.35) : Theme.hairline
          Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
          Behavior on border.color { ColorAnimation { duration: Theme.ms(120) } }

          Row {
            id: idleRow
            anchors.centerIn: parent
            spacing: 7
            Label {
              anchors.verticalCenter: parent.verticalCenter
              text: I18n.t("Boşta saat")
              font.pixelSize: 12
              color: idleChip.on ? Theme.fg : Theme.secondary
            }
            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: 26; height: 14; radius: 7
              color: idleChip.on ? Theme.blue : Theme.ink(Theme.light ? 0.16 : 0.22)
              Behavior on color { ColorAnimation { duration: Theme.ms(140) } }
              Rectangle {
                width: 10; height: 10; radius: 5
                y: 2
                x: idleChip.on ? parent.width - width - 2 : 2
                color: "#ffffff"
                Behavior on x {
                  enabled: !Theme.reduceMotion
                  SpringAnimation { spring: 6; damping: 0.55; epsilon: 0.2 }
                }
              }
            }
          }
          MouseArea {
            id: idleMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: island.setConfig("idleClock", !idleChip.on)
          }
          Accessible.role: Accessible.CheckBox
          Accessible.name: I18n.t("Boşta saat")
          Accessible.checked: idleChip.on
          Accessible.onPressAction: island.setConfig("idleClock", !idleChip.on)
        }

        Item {
          id: manageButton
          anchors.verticalCenter: parent.verticalCenter
          width: manageLabel.implicitWidth + 16
          height: 26
          Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: manageMouse.containsMouse ? Theme.fillHover : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
          }
          Label {
            id: manageLabel
            anchors.centerIn: parent
            text: I18n.t("Yönet")
            font.pixelSize: 12
            strong: true
            color: Theme.blue
          }
          MouseArea {
            id: manageMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            // Keep the picker measured inside the popup height.
            onClicked: page.pickerOpen = true
          }
          Accessible.role: Accessible.Button
          Accessible.name: I18n.t("Kısayolları düzenle")
          Accessible.onPressAction: page.pickerOpen = true
        }
      }
    }

    // ---- real live notifications (newest first, up to three)
    Item {
      visible: page.liveNotifications.length > 0
      width: parent.width
      height: visible ? notifCol.implicitHeight : 0

      Column {
        id: notifCol
        width: parent.width
        spacing: 6

        Item {
          width: parent.width
          height: 24
          Label {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("Bildirimler") + " " + page.liveNotifications.length
            font.pixelSize: 12
            strong: true
            color: Theme.fg
          }
          Label {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("Tümünü temizle")
            font.pixelSize: 11
            color: clearMouse.containsMouse ? Theme.fg : Theme.secondary
            MouseArea {
              id: clearMouse
              anchors.fill: parent
              anchors.margins: -4
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: page.clearNotifications()
            }
          }
        }

        Repeater {
          model: page.liveNotifications
          delegate: Rectangle {
            id: notifRow
            required property var modelData
            readonly property var notification: modelData
            readonly property var action: notification.actions && notification.actions.length > 0 ? notification.actions[0] : null
            width: notifCol.width
            height: notifRowContent.implicitHeight + 16
            radius: 12
            color: Theme.fill

            Column {
              id: notifRowContent
              anchors.left: parent.left
              anchors.leftMargin: 12
              anchors.right: parent.right
              anchors.rightMargin: 12
              anchors.verticalCenter: parent.verticalCenter
              spacing: 3

              Row {
                width: parent.width
                spacing: 6
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: 6; height: 6; radius: 3
                  color: Theme.blue
                }
                Label {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - 12
                  text: (notifRow.notification.app || notifRow.notification.summary) + "  ·  " + page.relativeTime(notifRow.notification.ts)
                  font.pixelSize: 11
                  strong: true
                  color: Theme.secondary
                }
              }
              Label {
                width: parent.width
                text: notifRow.notification.summary
                font.pixelSize: 13
                strong: true
                color: Theme.fg
              }
              Label {
                width: parent.width
                visible: notifRow.notification.body !== ""
                text: notifRow.notification.body
                font.pixelSize: 11
                color: Theme.secondary
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
              }
              Row {
                spacing: 12
                Label {
                  visible: notifRow.action !== null
                  text: notifRow.action ? notifRow.action.label : ""
                  font.pixelSize: 11
                  strong: true
                  color: actionMouse.containsMouse ? Theme.fg : Theme.blue
                  MouseArea {
                    id: actionMouse
                    anchors.fill: parent
                    anchors.margins: -4
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (notifRow.action) page.runNotificationAction(notifRow.notification, notifRow.action)
                  }
                }
                Label {
                  text: I18n.t("Kapat")
                  font.pixelSize: 11
                  strong: true
                  color: dismissMouse.containsMouse ? Theme.fg : Theme.secondary
                  MouseArea {
                    id: dismissMouse
                    anchors.fill: parent
                    anchors.margins: -4
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: page.dismissNotification(notifRow.notification)
                  }
                }
              }
            }
          }
        }
      }
    }

    // ---- now playing / timer
    Rectangle {
      visible: page.hasMusic || page.hasTimer
      width: parent.width
      height: visible ? 60 : 0
      radius: 18
      color: Theme.fill

      Item {
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 14

        IslandButton {
          id: playButton
          visible: page.hasMusic
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          size: 32
          filled: false
          icon: island.music.playing ? "pause" : "play"
          iconSize: 15
          accessibleName: island.music.playing ? I18n.t("Duraklat") : I18n.t("Çal")
          onClicked: island.music.togglePlaying()
        }

        Column {
          visible: page.hasMusic
          anchors.left: page.hasMusic ? playButton.right : parent.left
          anchors.leftMargin: page.hasMusic ? 10 : 4
          anchors.right: timerLabel.left
          anchors.rightMargin: 10
          anchors.verticalCenter: parent.verticalCenter
          spacing: 4

          Label {
            width: parent.width
            text: island.music.title
            font.pixelSize: 13
            strong: true
            color: Theme.fg
          }
          Rectangle {
            width: parent.width
            height: 2
            radius: 1
            color: Theme.ink(Theme.light ? 0.12 : 0.18)
            Rectangle {
              width: parent.width * Math.max(0, Math.min(1, island.music.length > 0 ? island.music.position / island.music.length : 0))
              height: parent.height
              radius: 1
              color: Theme.blue
            }
          }
          Label {
            width: parent.width
            text: island.music.artist
            font.pixelSize: 11
            color: Theme.secondary
          }
        }

        Icon {
          visible: page.hasTimer && !page.hasMusic
          anchors.left: parent.left
          anchors.leftMargin: 6
          anchors.verticalCenter: parent.verticalCenter
          name: "timer"
          size: 16
          color: Theme.secondary
        }

        Label {
          id: timerLabel
          visible: page.hasTimer
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: I18n.t("Zamanlayıcı") + " " + island.timer.display
          font.pixelSize: 13
          strong: true
          tabular: true
          color: Theme.fg
        }
      }
    }

    // ---- the bar's center is under the island: offer to make room
    Rectangle {
      visible: island.barHint
      width: parent.width
      height: 52
      radius: 18
      color: Theme.fill
      GlassSheen {}
      Icon {
        id: barIcon
        x: 14
        anchors.verticalCenter: parent.verticalCenter
        name: "sparkles"
        size: 18
        color: Theme.secondary
      }
      Column {
        anchors.left: barIcon.right
        anchors.leftMargin: 12
        anchors.right: barButtons.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1
        Label {
          width: parent.width
          text: island.onIslandsBar ? I18n.t("Bar'ın ortası dolu") : I18n.t("Önerilen: Islands bar")
          font.pixelSize: 13
          strong: true
        }
        Label {
          width: parent.width
          text: island.onIslandsBar ? I18n.t("Öğeler sağa taşınır, geri alınabilir") : I18n.t("Ada onunla tasarlandı, geri alınabilir")
          font.pixelSize: 12
          color: Theme.secondary
        }
      }
      Row {
        id: barButtons
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        IslandButton {
          size: 34
          text: island.onIslandsBar ? I18n.t("Yer aç") : I18n.t("Kur")
          fontSize: 13
          prominent: true
          tint: Theme.blue
          accessibleName: island.onIslandsBar ? I18n.t("Bar'ın ortasındaki öğeleri sağa taşı") : I18n.t("Islands bar'ı kur ve bar'ın ortasını boşalt")
          onClicked: island.makeRoomInBar()
        }
        IslandButton {
          size: 34
          icon: "x"
          iconSize: 14
          filled: false
          tint: Theme.secondary
          accessibleName: I18n.t("Bir daha gösterme")
          onClicked: island.setConfig("barHintDismissed", true)
        }
      }
    }

    // ---- screen recording in progress
    Rectangle {
      visible: island.recording.active
      width: parent.width
      height: 46
      radius: 23
      color: Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.14)
      Row {
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: 12; height: 12; radius: 6
          color: Theme.red
        }
        Label {
          anchors.verticalCenter: parent.verticalCenter
          text: I18n.t("Ekran kaydı %1").arg(island.timer.format(island.nowMs - island.recording.startedAt, false))
          font.pixelSize: 14
          strong: true
          tabular: true
          color: Theme.red
        }
      }
      IslandButton {
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        size: 34
        text: I18n.t("Durdur")
        prominent: true
        tint: Theme.red
        accessibleName: I18n.t("Ekran kaydını durdur")
        onClicked: { island.recording.stop(); island.collapse() }
      }
    }

    // ---- shortcuts: a hand of cards (pages/ShortcutDeck.qml)
    ShortcutDeck {
      id: deck
      width: parent.width
      height: implicitHeight
      island: page.island
      shown: page.shown
    }
  }

  onShownChanged: if (!shown) page.pickerOpen = false

  ShortcutPicker {
    z: 20
    anchors.fill: parent
    island: page.island
    open: page.pickerOpen
    onCloseRequested: page.pickerOpen = false
  }
}
