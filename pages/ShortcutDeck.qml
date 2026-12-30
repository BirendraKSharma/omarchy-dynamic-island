import QtQuick
import "../components"

// Compact launch shortcuts: one icon button per chosen shortcut, centered
// under the Home cards. Shortcuts are chosen and ordered in ShortcutPicker
// (Home's Manage button).
Item {
  id: deck

  property var island
  property bool shown: true

  readonly property var items: island ? island.shortcuts : []
  readonly property int count: items.length
  readonly property int maxVisible: 12
  readonly property int gap: 8
  readonly property int buttonSize: 36
  readonly property int shownCount: Math.min(count, maxVisible)
  readonly property real rowWidth: shownCount > 0
    ? shownCount * buttonSize + (shownCount - 1) * gap : 0

  implicitHeight: count > 0 ? buttonSize + 4 : 0
  visible: count > 0
  clip: true

  Accessible.role: Accessible.List
  Accessible.name: I18n.t("Kısayollar")

  Row {
    x: Math.max(0, (deck.width - deck.rowWidth) / 2)
    anchors.verticalCenter: parent.verticalCenter
    spacing: deck.gap

    Repeater {
      model: deck.items.slice(0, deck.maxVisible)
      delegate: IslandButton {
        required property var modelData
        readonly property var item: modelData || ({})
        size: deck.buttonSize
        icon: item.image ? "" : (item.icon || "arrow-up-right")
        iconSource: item.image || ""
        iconSize: 18
        filled: true
        fillColor: Theme.fill
        tint: Theme.fg
        enabled2: deck.shown
        accessibleName: item.label || I18n.t("Kısayol")
        hint: item.label || ""
        onClicked: deck.island.runShortcut(item)
      }
    }
  }
}
