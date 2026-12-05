import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The Omascale mark: three machines joined in a mesh. Drawn with plain
// rectangles rather than a font glyph or SVG so it stays crisp at bar size
// and takes the theme color.
//
//   connected   three solid nodes, joined
//   off         the links drop away and the nodes fade
//   warning     a badge in the corner (the device needs logging in)
Item {
  id: root

  property real iconSize: Style.font.icon
  property color color: Commons.Color.foreground
  property color badgeColor: Commons.Color.urgent
  property bool connected: true
  property bool warning: false

  width: iconSize
  height: iconSize
  implicitWidth: iconSize
  implicitHeight: iconSize

  readonly property real node: Math.max(3, Math.round(iconSize * 0.3))
  readonly property real stroke: Math.max(1, Math.round(iconSize * 0.09))
  // Node centers: one on top, two along the bottom.
  readonly property point nodeTop: Qt.point(iconSize / 2, node / 2)
  readonly property point nodeLeft: Qt.point(node / 2, iconSize - node / 2)
  readonly property point nodeRight: Qt.point(iconSize - node / 2, iconSize - node / 2)

  Link { from: root.nodeTop; to: root.nodeLeft }
  Link { from: root.nodeTop; to: root.nodeRight }
  Link { from: root.nodeLeft; to: root.nodeRight }

  Node { at: root.nodeTop }
  Node { at: root.nodeLeft }
  Node { at: root.nodeRight }

  BorderSurface {
    visible: root.warning
    width: Math.max(7, parent.width * 0.42)
    height: width
    radius: width / 2
    color: root.badgeColor
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    borderSpec: Border.flat(Commons.Color.popups.background, 1)

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "!"
      color: Commons.Color.background
      font.family: Style.font.family
      font.pixelSize: Math.max(6, parent.height * 0.72)
      font.bold: true
    }
  }

  component Node: Rectangle {
    property point at
    x: at.x - width / 2
    y: at.y - height / 2
    width: root.node
    height: root.node
    radius: width / 2
    color: root.color
    opacity: root.connected ? 1 : 0.45
    Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
  }

  component Link: Rectangle {
    property point from
    property point to
    readonly property real dx: to.x - from.x
    readonly property real dy: to.y - from.y
    width: Math.sqrt(dx * dx + dy * dy)
    height: root.stroke
    x: (from.x + to.x) / 2 - width / 2
    y: (from.y + to.y) / 2 - height / 2
    rotation: Math.atan2(dy, dx) * 180 / Math.PI
    antialiasing: true
    color: root.color
    opacity: root.connected ? 0.85 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
  }
}
