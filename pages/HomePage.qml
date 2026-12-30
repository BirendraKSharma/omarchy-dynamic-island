import QtQuick
import Quickshell
import Quickshell.Io
import "../components"

// Home: quiet controls (DND, idle clock, shortcut manage), live Omarchy
// notifications, a compact now-playing / timer card and the shortcut row.
// The date/time and live weather live in the shared island header; battery
// and language/theme controls were removed.
Page {
  id: page

  property var island
  implicitHeight: pickerOpen ? Math.max(col.implicitHeight + 8, 420) : col.implicitHeight + 8

  property bool pickerOpen: false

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
    spacing: 12

    // ---- quiet controls: DND, idle clock, shortcut manage
    Item {
      width: parent.width
      height: 30

      Item {
        id: dndHit
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: dndRow.implicitWidth + 14
        height: parent.height

        Row {
          id: dndRow
          anchors.centerIn: parent
          spacing: 8
          Icon {
            anchors.verticalCenter: parent.verticalCenter
            name: "moon"
            size: 14
            color: page.dnd ? Theme.orange : Theme.secondary
          }
          Label {
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("Rahatsız etme")
            font.pixelSize: 13
            strong: page.dnd
            color: page.dnd ? Theme.fg : dndMouse.containsMouse ? Theme.fg : Theme.secondary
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

      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Theme.hairline
      }

      Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14

        // Idle clock switch: the bar clock at rest, or a small island mark.
        Item {
          id: idleChip
          readonly property bool on: island.cfg("idleClock") !== false
          anchors.verticalCenter: parent.verticalCenter
          width: idleRow.implicitWidth + 10
          height: parent.height

          Row {
            id: idleRow
            anchors.centerIn: parent
            spacing: 8
            Label {
              anchors.verticalCenter: parent.verticalCenter
              text: I18n.t("Boşta saat")
              font.pixelSize: 13
              color: idleChip.on ? Theme.fg : idleMouse.containsMouse ? Theme.fg : Theme.secondary
            }
            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: 28
              height: 15
              radius: 7.5
              color: idleChip.on ? Theme.orange : Theme.ink(Theme.light ? 0.16 : 0.22)
              Behavior on color { ColorAnimation { duration: Theme.ms(140) } }
              Rectangle {
                width: 11
                height: 11
                radius: 5.5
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
          width: manageLabel.implicitWidth + 10
          height: parent.height
          Label {
            id: manageLabel
            anchors.centerIn: parent
            text: I18n.t("Yönet")
            font.pixelSize: 13
            strong: true
            color: manageMouse.containsMouse ? Theme.fg : Theme.orange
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
        spacing: 0

        Item {
          width: parent.width
          height: 30
          Label {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("Bildirimler") + " " + page.liveNotifications.length
            font.pixelSize: 13
            strong: true
            color: Theme.fg
          }
          Label {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("Tümünü temizle")
            font.pixelSize: 12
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
          Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Theme.hairline
          }
        }

        Repeater {
          model: page.liveNotifications
          delegate: Item {
            id: notifRow
            required property var modelData
            readonly property var notification: modelData
            readonly property var action: notification.actions && notification.actions.length > 0 ? notification.actions[0] : null
            width: notifCol.width
            height: textCol.implicitHeight + 22

            Rectangle {
              id: notifDot
              x: 2
              y: textCol.y + 6
              width: 5
              height: 5
              radius: 2.5
              color: Theme.orange
            }

            Column {
              id: textCol
              x: 16
              y: 11
              width: Math.max(40, notifRow.width - x - actionsRow.width - 16)
              spacing: 3

              Label {
                width: parent.width
                text: (notifRow.notification.app || notifRow.notification.summary) + "  ·  " + page.relativeTime(notifRow.notification.ts)
                font.pixelSize: 11
                strong: true
                color: Theme.secondary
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
                font.pixelSize: 12
                color: Theme.secondary
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
              }
            }

            Row {
              id: actionsRow
              anchors.right: parent.right
              y: textCol.y + 1
              spacing: 16

              Label {
                visible: notifRow.action !== null
                text: notifRow.action ? notifRow.action.label : ""
                font.pixelSize: 12
                strong: true
                color: actionMouse.containsMouse ? Theme.fg : Theme.orange
                MouseArea {
                  id: actionMouse
                  anchors.fill: parent
                  anchors.margins: -5
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: if (notifRow.action) page.runNotificationAction(notifRow.notification, notifRow.action)
                }
              }
              Label {
                text: I18n.t("Kapat")
                font.pixelSize: 12
                strong: true
                color: dismissMouse.containsMouse ? Theme.fg : Theme.secondary
                MouseArea {
                  id: dismissMouse
                  anchors.fill: parent
                  anchors.margins: -5
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: page.dismissNotification(notifRow.notification)
                }
              }
            }

            Rectangle {
              anchors.bottom: parent.bottom
              width: parent.width
              height: 1
              color: Theme.hairline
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
              color: Theme.fg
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

    // ---- shortcuts: compact icon row (pages/ShortcutDeck.qml)
    ShortcutDeck {
      id: deck
      width: parent.width
      height: implicitHeight
      island: page.island
      shown: page.shown
    }
  }

  onShownChanged: {
    if (!shown) page.pickerOpen = false
    else page.clockTick = Date.now() / 1000
  }

  ShortcutPicker {
    z: 20
    anchors.fill: parent
    island: page.island
    open: page.pickerOpen
    onCloseRequested: page.pickerOpen = false
  }
}
