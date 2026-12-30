import QtQuick
import Quickshell
import Quickshell.Io
import "../components"
import "../components/CalendarModel.js" as Model
import "../components/CalendarTasks.js" as Tasks

// Month calendar and the day's tasks, reading and writing Cronos-Calendar's
// task store (~/.local/state/omarchy/clock-tasks.json). The grid keeps
// Cronos's month layout and pending/done dots; the list under it shows the
// selected day's tasks and can tick, delete or add one. Reminders stay with
// Cronos's own systemd timer because they live in the same store.
Page {
  id: page

  property var island

  implicitHeight: col.implicitHeight + 8

  // ---- task store
  readonly property string taskStoreDir: island.home + "/.local/state/omarchy"
  readonly property string taskStorePath: taskStoreDir + "/clock-tasks.json"
  property bool storeReady: false
  property bool loaded: false
  property var taskStore: Tasks.empty()
  property int taskSequence: 0

  // ---- holidays: Cronos's Japan and Nepal lists
  property var japaneseHolidays: ({})
  property var nepaliHolidays: ({})

  // ---- date and month
  readonly property date today: new Date(island.nowMs)
  readonly property string todayKey: Model.keyForDate(today)
  property string selectedKey: ""
  property string previousTodayKey: ""
  property int viewYear: today.getFullYear()
  property int viewMonth: today.getMonth()

  readonly property var locale: Qt.locale(island.localeName)
  readonly property int weekStart: Model.normalizedWeekStart(null, locale.firstDayOfWeek)
  readonly property var weekdays: Model.weekdayOrder(weekStart)
  readonly property var weeks: Model.monthGrid(viewYear, viewMonth, weekStart, todayKey)

  readonly property real cellSpacing: 4
  readonly property real cellWidth: Math.max(1, (width - 16 - 6 * cellSpacing) / 7)
  readonly property real cellHeight: 32

  readonly property var selectedPending: {
    var store = page.taskStore
    return Tasks.pendingFor(store, page.selectedKey)
  }
  readonly property var selectedDone: {
    var store = page.taskStore
    return Tasks.doneFor(store, page.selectedKey)
  }
  readonly property var selectedTasks: selectedPending.concat(selectedDone)

  function fileText(file) {
    try {
      if (typeof file.text === "function") return String(file.text())
      if (typeof file.text === "string") return file.text
    } catch (e) {}
    return ""
  }

  function loadTasks(raw) {
    var rawText = String(raw || "")
    page.taskStore = Tasks.parse(rawText)
    page.loaded = true
    if (Tasks.needsRewrite(rawText) && page.storeReady) page.saveTasks()
  }

  function saveTasks() {
    if (!page.storeReady) return
    tasksFile.setText(Tasks.serialize(page.taskStore))
  }

  function applyTask(next) {
    if (!page.loaded || !page.storeReady) return
    page.taskStore = next
    page.saveTasks()
  }

  function nextTaskId() {
    page.taskSequence++
    return Date.now().toString(36) + "-" + page.taskSequence.toString(36)
  }

  function commitDraft() {
    var text = String(taskField.text || "").replace(/^\s+|\s+$/g, "")
    if (text === "" || !page.loaded || !page.storeReady) return
    page.applyTask(Tasks.add(page.taskStore, page.selectedKey, text, page.nextTaskId()))
    taskField.text = ""
  }

  function toggleTask(dayKey, id) {
    page.applyTask(Tasks.toggle(page.taskStore, dayKey, id))
  }

  function removeTask(dayKey, id) {
    page.applyTask(Tasks.remove(page.taskStore, dayKey, id))
  }

  function dateForKey(key) {
    var parsed = Model.parseDayKey(key)
    return parsed !== null ? parsed : new Date(page.island.nowMs)
  }

  function upperLocal(value) {
    var text = String(value || "")
    return (I18n.lang === "tr" ? text.split("i").join("İ") : text).toUpperCase()
  }

  function capitalize(value) {
    var text = String(value || "")
    return text.length ? text.charAt(0).toUpperCase() + text.substring(1) : text
  }

  readonly property string monthLabel: capitalize(locale.monthName(viewMonth, Locale.LongFormat)) + " " + viewYear
  readonly property date selectedDate: dateForKey(selectedKey)
  readonly property string selectedDayLabel: upperLocal(locale.toString(selectedDate, "dddd, d MMMM"))
  readonly property string japaneseHolidayName: Model.getHolidayName(japaneseHolidays, selectedDate.getFullYear(), selectedDate.getMonth(), selectedDate.getDate())
  readonly property string nepaliHolidayName: Model.getHolidayName(nepaliHolidays, selectedDate.getFullYear(), selectedDate.getMonth(), selectedDate.getDate())
  readonly property bool hasSelectedHoliday: japaneseHolidayName !== "" || nepaliHolidayName !== ""

  function weekdayLabel(weekday) {
    return upperLocal(locale.dayName(weekday, Locale.ShortFormat))
  }

  function stepMonth(delta) {
    var next = Model.stepMonth(page.viewYear, page.viewMonth, delta)
    page.viewYear = next.year
    page.viewMonth = next.month
    var base = page.dateForKey(page.selectedKey)
    var lastDay = new Date(next.year, next.month + 1, 0).getDate()
    page.selectedKey = Model.dateKey(next.year, next.month, Math.min(base.getDate(), lastDay))
  }

  function goToToday() {
    var now = page.today
    page.viewYear = now.getFullYear()
    page.viewMonth = now.getMonth()
    page.selectedKey = page.todayKey
  }

  function selectDay(cell) {
    page.selectedKey = cell.key
    if (!cell.inMonth) {
      page.viewYear = cell.year
      page.viewMonth = cell.month
    }
  }

  function priorityColor(value) {
    var p = Tasks.cleanPriority(value)
    if (p === "high") return Theme.red
    if (p === "medium") return Theme.orange
    if (p === "low") return Theme.blue
    return Theme.secondary
  }

  function priorityLabel(value) {
    var p = Tasks.cleanPriority(value)
    if (p === "high") return I18n.t("Yüksek")
    if (p === "medium") return I18n.t("Orta")
    if (p === "low") return I18n.t("Düşük")
    return ""
  }

  Component.onCompleted: {
    page.selectedKey = page.todayKey
    page.previousTodayKey = page.todayKey
    storeSecure.running = true
  }

  onTodayKeyChanged: {
    var previous = page.previousTodayKey
    page.previousTodayKey = page.todayKey
    if (page.selectedKey === previous) {
      page.selectedKey = page.todayKey
      var now = page.today
      page.viewYear = now.getFullYear()
      page.viewMonth = now.getMonth()
    }
  }

  // Keep the store owner-only: Cronos's ClockReminders.sh expects the same
  // directory mode (0700) and file mode (0600). Making the file here also
  // means the calendar works without Cronos installed and without letting
  // FileView create a world-readable file first.
  Process {
    id: storeSecure
    running: false
    command: ["sh", "-c",
      "umask 077; mkdir -p \"$1\" && { [ -e \"$2\" ] || : > \"$2\"; } && chmod 600 \"$2\"",
      "sh", page.taskStoreDir, page.taskStorePath]
    onExited: page.storeReady = true
  }

  FileView {
    id: japanHolidaysFile
    path: Qt.resolvedUrl("../holidays.json").toString().replace("file://", "")
    watchChanges: true
    printErrors: false
    onLoaded: page.japaneseHolidays = Model.parseHolidayData(page.fileText(japanHolidaysFile))
    onLoadFailed: page.japaneseHolidays = ({})
    onFileChanged: reload()
  }

  FileView {
    id: nepalHolidaysFile
    path: Qt.resolvedUrl("../NP.json").toString().replace("file://", "")
    watchChanges: true
    printErrors: false
    onLoaded: page.nepaliHolidays = Model.parseHolidayData(page.fileText(nepalHolidaysFile))
    onLoadFailed: page.nepaliHolidays = ({})
    onFileChanged: reload()
  }

  FileView {
    id: tasksFile
    path: page.storeReady ? page.taskStorePath : ""
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: page.loadTasks(page.fileText(tasksFile))
    onLoadFailed: page.loadTasks("")
    onFileChanged: reload()
  }

  Column {
    id: col
    x: 8
    y: 4
    width: parent.width - 16
    spacing: 6

    // ---- month heading
    Item {
      width: parent.width
      height: 30

      IslandButton {
        id: prevButton
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        size: 28
        icon: "chevron-left"
        iconSize: 15
        filled: false
        accessibleName: I18n.t("Önceki ay")
        onClicked: page.stepMonth(-1)
      }

      Label {
        anchors.centerIn: parent
        width: parent.width - 200
        horizontalAlignment: Text.AlignHCenter
        text: page.monthLabel
        font.pixelSize: 15
        strong: true
        color: Theme.fg
      }

      Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Rectangle {
          id: todayChip
          width: todayText.implicitWidth + 20
          height: 26
          radius: height / 2
          color: todayMouse.pressed ? Theme.fillPressed : todayMouse.containsMouse ? Theme.fillHover : Theme.fill
          border.width: 1
          border.color: page.viewYear === page.today.getFullYear()
            && page.viewMonth === page.today.getMonth()
            && page.selectedKey === page.todayKey ? Theme.blue : Theme.hairline
          Behavior on color { ColorAnimation { duration: Theme.ms(120) } }

          Label {
            id: todayText
            anchors.centerIn: parent
            text: I18n.t("Bugün")
            font.pixelSize: 11
            strong: true
            color: Theme.fg
          }
          MouseArea {
            id: todayMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: page.goToToday()
          }
          Accessible.role: Accessible.Button
          Accessible.name: I18n.t("Bugün")
          Accessible.onPressAction: page.goToToday()
        }

        IslandButton {
          id: nextButton
          anchors.verticalCenter: parent.verticalCenter
          size: 28
          icon: "chevron-right"
          iconSize: 15
          filled: false
          accessibleName: I18n.t("Sonraki ay")
          onClicked: page.stepMonth(1)
        }
      }
    }

    // ---- weekday heading
    Row {
      width: parent.width
      height: 16
      spacing: page.cellSpacing

      Repeater {
        model: page.weekdays
        delegate: Label {
          required property var modelData
          width: page.cellWidth
          height: 16
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
          text: page.weekdayLabel(modelData)
          font.pixelSize: 10
          strong: true
          color: Theme.tertiary
        }
      }
    }

    // ---- month grid
    Column {
      id: grid
      width: parent.width
      spacing: 3

      Repeater {
        model: page.weeks
        delegate: Row {
          id: weekRow
          required property var modelData
          spacing: page.cellSpacing

          Repeater {
            model: weekRow.modelData.days
            delegate: Rectangle {
              id: dayCell
              required property var modelData
              readonly property string key: modelData.key
              readonly property var flags: {
                var store = page.taskStore
                return Tasks.dotFlags(store, key, 4)
              }
              readonly property bool selected: key === page.selectedKey
              readonly property bool hasTasks: flags.length > 0
              readonly property bool isJapaneseHoliday: Model.isHoliday(page.japaneseHolidays, modelData.year, modelData.month, modelData.day)
              readonly property bool isNepaliHoliday: Model.isHoliday(page.nepaliHolidays, modelData.year, modelData.month, modelData.day)
              readonly property bool hasHoliday: isJapaneseHoliday || isNepaliHoliday
              readonly property string holidayLabel: {
                var names = []
                if (isJapaneseHoliday) names.push(I18n.t("Japonya") + ": " + Model.getHolidayName(page.japaneseHolidays, modelData.year, modelData.month, modelData.day))
                if (isNepaliHoliday) names.push(I18n.t("Nepal") + ": " + Model.getHolidayName(page.nepaliHolidays, modelData.year, modelData.month, modelData.day))
                return names.join(" · ")
              }

              width: page.cellWidth
              height: page.cellHeight
              radius: 9
              color: selected
                ? Theme.fillHover
                : dayMouse.containsMouse
                  ? Theme.fill
                  : modelData.inMonth && isJapaneseHoliday
                    ? Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.16)
                    : modelData.inMonth && isNepaliHoliday
                      ? Qt.rgba(Theme.yellow.r, Theme.yellow.g, Theme.yellow.b, 0.16)
                      : modelData.inMonth ? Theme.fill : "transparent"
              border.width: selected || modelData.today ? (selected ? 1.5 : 1) : 0
              border.color: selected ? Theme.blue : Theme.ink(0.28)
              Behavior on color { ColorAnimation { duration: Theme.ms(120) } }

              Label {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 3
                text: modelData.day
                font.pixelSize: 13
                strong: modelData.today || selected || dayCell.hasHoliday
                color: !modelData.inMonth
                  ? Theme.tertiary
                  : dayCell.isJapaneseHoliday
                    ? Theme.red
                    : dayCell.isNepaliHoliday
                      ? Theme.yellow
                      : modelData.today || selected
                        ? Theme.fg
                        : modelData.weekend ? Theme.secondary : Theme.fg
              }

              Row {
                visible: dayCell.hasTasks
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 4
                spacing: 2

                Repeater {
                  model: dayCell.flags
                  delegate: Rectangle {
                    required property var modelData
                    width: 4
                    height: 4
                    radius: 2
                    color: modelData === true ? Theme.blue : Theme.green
                  }
                }
              }

              MouseArea {
                id: dayMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: page.selectDay(dayCell.modelData)
              }
              Accessible.role: Accessible.Button
              Accessible.name: page.locale.toString(
                new Date(modelData.year, modelData.month, modelData.day), "d MMMM yyyy")
                + (dayCell.holidayLabel !== "" ? ", " + dayCell.holidayLabel : "")
              Accessible.selected: dayCell.selected
              Accessible.onPressAction: page.selectDay(dayCell.modelData)
            }
          }
        }
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Theme.hairline
    }

    // ---- selected day heading
    Column {
      width: parent.width
      spacing: 3

      Label {
        width: parent.width
        text: page.selectedDayLabel
        font.pixelSize: 11
        strong: true
        color: Theme.secondary
      }

      Row {
        visible: page.japaneseHolidayName !== ""
        width: parent.width
        spacing: 5

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: 5
          height: 5
          radius: 3
          color: Theme.red
        }
        Label {
          width: parent.width - 10
          text: I18n.t("Japonya") + ": " + page.japaneseHolidayName
          font.pixelSize: 10
          elide: Text.ElideRight
          color: Theme.secondary
        }
      }

      Row {
        visible: page.nepaliHolidayName !== ""
        width: parent.width
        spacing: 5

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: 5
          height: 5
          radius: 3
          color: Theme.yellow
        }
        Label {
          width: parent.width - 10
          text: I18n.t("Nepal") + ": " + page.nepaliHolidayName
          font.pixelSize: 10
          elide: Text.ElideRight
          color: Theme.secondary
        }
      }
    }

    // ---- selected day tasks
    Item {
      width: parent.width
      height: 96

      Label {
        anchors.centerIn: parent
        visible: page.loaded && page.selectedTasks.length === 0
        text: I18n.t("Bu güne görev eklenmedi")
        font.pixelSize: 12
        color: Theme.tertiary
      }

      ListView {
        id: taskList
        anchors.fill: parent
        visible: page.selectedTasks.length > 0
        clip: true
        spacing: 3
        model: page.selectedTasks
        boundsBehavior: Flickable.StopAtBounds
        WheelHandler {
          onWheel: event => {
            if (taskList.contentHeight > taskList.height)
              taskList.contentY = Math.max(0, Math.min(
                Math.max(0, taskList.contentHeight - taskList.height),
                taskList.contentY - event.angleDelta.y / 2))
          }
        }

        delegate: Item {
          id: taskRow
          required property var modelData
          readonly property var task: modelData
          readonly property bool done: task.done === true
          readonly property bool hasDue: String(task.dueTime || "") !== ""
          readonly property bool hasPriority: Tasks.cleanPriority(task.priority) !== null
          readonly property var tags: Array.isArray(task.tags) ? task.tags : []
          readonly property string noteText: {
            var lines = Tasks.noteLines(task.note, 1)
            return lines.length ? lines[0] : ""
          }
          readonly property bool hasMeta: hasDue || hasPriority || tags.length > 0

          width: taskList.width
          height: taskBody.implicitHeight + 8

          Rectangle {
            id: tick
            x: 0
            y: 2
            width: 18
            height: 18
            radius: 5
            color: taskRow.done ? Theme.blue : Theme.fill
            border.width: 1.25
            border.color: taskRow.done ? Theme.blue : Theme.ink(0.28)

            Icon {
              anchors.centerIn: parent
              visible: taskRow.done
              name: "check"
              size: 12
              color: Theme.onTint
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: page.toggleTask(page.selectedKey, taskRow.task.id)
            }
            Accessible.role: Accessible.CheckBox
            Accessible.name: taskRow.done ? I18n.t("Görevi geri al") : I18n.t("Görevi tamamla")
            Accessible.checked: taskRow.done
            Accessible.onPressAction: page.toggleTask(page.selectedKey, taskRow.task.id)
          }

          Column {
            id: taskBody
            anchors.left: tick.right
            anchors.leftMargin: 8
            anchors.right: removeButton.left
            anchors.rightMargin: 4
            anchors.top: parent.top
            anchors.topMargin: 2
            spacing: 1

            Label {
              width: parent.width
              text: taskRow.task.text
              font.pixelSize: 13
              font.strikeout: taskRow.done
              color: taskRow.done ? Theme.tertiary : Theme.fg
            }

            Row {
              visible: taskRow.hasMeta
              spacing: 5

              Icon {
                visible: taskRow.hasDue
                anchors.verticalCenter: parent.verticalCenter
                name: "alarm"
                size: 11
                color: Theme.secondary
              }
              Label {
                visible: taskRow.hasDue
                anchors.verticalCenter: parent.verticalCenter
                text: taskRow.task.dueTime || ""
                font.pixelSize: 10
                color: Theme.secondary
              }
              Rectangle {
                visible: taskRow.hasPriority
                anchors.verticalCenter: parent.verticalCenter
                width: 6
                height: 6
                radius: 3
                color: page.priorityColor(taskRow.task.priority)
              }
              Label {
                visible: taskRow.hasPriority
                anchors.verticalCenter: parent.verticalCenter
                text: page.priorityLabel(taskRow.task.priority)
                font.pixelSize: 10
                color: Theme.secondary
              }
              Repeater {
                model: taskRow.tags.slice(0, 2)
                delegate: Label {
                  required property var modelData
                  anchors.verticalCenter: parent.verticalCenter
                  text: "#" + modelData
                  font.pixelSize: 10
                  color: Theme.tertiary
                }
              }
            }

            Label {
              width: parent.width
              visible: taskRow.noteText !== ""
              text: taskRow.noteText
              font.pixelSize: 10
              color: Theme.tertiary
            }
          }

          Item {
            id: removeButton
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 0
            width: 24
            height: 24

            Rectangle {
              anchors.fill: parent
              radius: 12
              color: removeMouse.containsMouse ? Theme.fillHover : "transparent"
              Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
            }
            Icon {
              anchors.centerIn: parent
              name: "x"
              size: 12
              color: removeMouse.containsMouse ? Theme.red : Theme.tertiary
            }
            MouseArea {
              id: removeMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: page.removeTask(page.selectedKey, taskRow.task.id)
            }
            Accessible.role: Accessible.Button
            Accessible.name: I18n.t("Görevi sil")
            Accessible.onPressAction: page.removeTask(page.selectedKey, taskRow.task.id)
          }
        }
      }
    }

    // ---- add task
    Rectangle {
      id: composer
      width: parent.width
      height: 34
      radius: height / 2
      color: Theme.fill
      border.width: 1
      border.color: taskField.activeFocus ? Theme.blue : Theme.hairline
      Behavior on border.color { ColorAnimation { duration: Theme.ms(120) } }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onClicked: taskField.forceActiveFocus()
      }

      TextInput {
        id: taskField
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.right: addButton.left
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        clip: true
        color: Theme.fg
        selectionColor: Theme.blue
        selectedTextColor: Theme.onTint
        selectByMouse: true
        maximumLength: 200
        font.family: Theme.font
        font.pixelSize: 13
        renderType: Text.NativeRendering
        Accessible.role: Accessible.EditableText
        Accessible.name: I18n.t("Görev ekle…")

        Keys.onReturnPressed: event => {
          page.commitDraft()
          event.accepted = true
        }
        Keys.onEnterPressed: event => {
          page.commitDraft()
          event.accepted = true
        }
        Keys.onEscapePressed: event => {
          if (text !== "") text = ""
          else page.island.collapse()
          event.accepted = true
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width
          visible: taskField.text === ""
          text: I18n.t("Görev ekle…")
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: Theme.tertiary
          font: taskField.font
          renderType: Text.NativeRendering
        }
      }

      IslandButton {
        id: addButton
        anchors.right: parent.right
        anchors.rightMargin: 3
        anchors.verticalCenter: parent.verticalCenter
        size: 28
        icon: "plus"
        iconSize: 14
        filled: false
        tint: taskField.text.trim() !== "" ? Theme.blue : Theme.tertiary
        enabled2: page.loaded && page.storeReady && taskField.text.trim() !== ""
        accessibleName: I18n.t("Görev ekle")
        onClicked: page.commitDraft()
      }
    }
  }
}
