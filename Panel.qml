import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Omascale: Tailscale from the bar, focused on how each machine is reached.
//
// The bar icon shows whether Tailscale is up. The panel has the on/off
// switch, the daemon preferences people flip most (accept routes, tailnet
// DNS, shields up), and every machine with how traffic gets there right now:
// direct or relayed, the traffic so far, and a latency measured on demand.
// From a machine you can ping it, open an SSH session in a terminal, or copy
// its IP.
//
// Keyboard: j/k or arrows move, Enter activates, p ping, s SSH, c copy IP,
// t on/off, r refresh, a admin console, Esc closes.
Panel {
  id: omascale
  moduleName: "augustobr1to.omascale"
  ipcTarget: "augustobr1to.omascale"
  manageIpc: false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // One flat cursor over everything focusable: the switch, the three
  // preferences, each machine, then the admin console row.
  readonly property var prefNames: ["acceptRoutes", "acceptDns", "shieldsUp"]
  readonly property int firstPeer: 1 + prefNames.length
  readonly property int adminIndex: firstPeer + ts.peers.length
  property int cursor: 0
  property bool cursorActive: false
  property real now: Date.now()

  readonly property var selectedPeer: cursor >= firstPeer && cursor < adminIndex ? ts.peers[cursor - firstPeer] : null

  // What the bar shows beside the icon, from the widget's `label` setting:
  // this machine's name, the tailnet, how many machines are online, the
  // plugin's own title, or nothing. A vertical bar has no room for text, and
  // a stopped Tailscale has nothing to name.
  readonly property string labelMode: String(setting("label", "Machine"))
  readonly property string barLabel: {
    if (vertical || labelMode === "Off") return ""
    if (labelMode === "Title") return "Omascale"
    if (!ts.running) return ""
    if (labelMode === "Tailnet") return ts.status.tailnet
    if (labelMode === "Online") return !ts.peersLoaded ? "" : strings.t("label.online")
      .arg(Commons.I18n.formatNumber(ts.onlineCount)).arg(Commons.I18n.formatNumber(ts.peers.length))
    return ts.status.selfName
  }
  readonly property bool vertical: bar ? bar.vertical : false
  // The open-panel mark spans the label as well as the icon.
  readonly property real openPanelIndicatorWidth: barLabel !== "" ? button.paintedContentWidth : 0

  readonly property color barIconColor: ts.running ? barForeground : Qt.darker(barForeground, 1.55)
  readonly property string tooltip: !ts.installed ? strings.t("meta.missing")
    : ts.needsLogin ? strings.t("tooltip.login")
    : ts.running ? strings.t("tooltip.running").arg(ts.status.selfName).arg(ts.status.selfIp)
    : strings.t("tooltip.stopped")

  function moveCursor(dy) {
    if (!cursorActive) { cursorActive = true; return }
    cursor = Math.max(0, Math.min(adminIndex, cursor + dy))
  }

  function activate() {
    if (cursor === 0) ts.toggleRunning()
    else if (cursor < firstPeer) ts.togglePref(prefNames[cursor - 1])
    else if (cursor < adminIndex) ts.ping(selectedPeer)
    else ts.openAdmin()
  }

  function sshTo(peer) {
    if (!peer || !peer.online) return
    ts.ssh(peer)
    close()
  }

  function ensureVisible(item) {
    var flick = panel.loadedContent ? panel.loadedContent.flick : null
    if (!flick || !item) return
    var pos = item.mapToItem(flick.contentItem, 0, 0)
    var margin = Style.space(8)
    if (pos.y < flick.contentY + margin) flick.contentY = Math.max(0, pos.y - margin)
    else if (pos.y + item.height > flick.contentY + flick.height - margin)
      flick.contentY = Math.min(Math.max(0, flick.contentHeight - flick.height), pos.y + item.height + margin - flick.height)
  }

  // Lines for one machine. Kept whole so translations can reorder them.
  function linkText(peer) {
    if (!peer) return ""
    if (peer.link === "direct") return strings.t("link.direct").arg(peer.endpoint)
    if (peer.link === "relay") return strings.t("link.relay").arg(peer.relay)
    if (peer.link === "peer-relay") return strings.t("link.peerRelay")
    if (peer.link === "idle") return strings.t("link.idle")
    var a = Model.age(peer.lastSeen, omascale.now)
    if (a.unit === "never") return strings.t("offline.never")
    if (a.unit === "now") return strings.t("offline.now")
    return strings.tn("offline." + a.unit, a.count).arg(Commons.I18n.formatNumber(a.count))
  }

  function bytesText(n) {
    var b = Model.formatBytes(n)
    return strings.t("bytes").arg(Commons.I18n.formatNumber(b.value, b.decimals)).arg(b.unit)
  }

  function trafficText(peer) {
    if (!peer || (peer.rx === 0 && peer.tx === 0)) return ""
    return strings.t("traffic").arg(bytesText(peer.rx)).arg(bytesText(peer.tx))
  }

  function pingText(peer) {
    if (!peer) return ""
    if (ts.pingingId === peer.id) return strings.t("ping.running")
    var p = ts.pings[peer.id]
    if (!p) return ""
    if (!p.ok) return strings.t("ping.failed")
    var ms = Commons.I18n.formatNumber(p.ms)
    return p.direct ? strings.t("ping.direct").arg(ms) : strings.t("ping.relay").arg(ms).arg(p.via)
  }

  function osGlyph(os) {
    if (os === "linux") return "\u{F033D}"
    if (os === "macos" || os === "ios") return "\u{F0035}"
    if (os === "android") return "\u{F0032}"
    if (os === "windows") return "\u{F05B3}"
    return "\u{F0379}"
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: if (opened) {
    cursorActive = false
    cursor = 0
    if (panel.loadedContent) panel.loadedContent.flick.contentY = 0
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }
  onAdminIndexChanged: if (cursor > adminIndex) cursor = adminIndex

  Service {
    id: ts
    settings: omascale.settings
    panelOpen: omascale.opened
    peersWanted: omascale.labelMode === "Online" && !omascale.vertical
    onStatusChanged: omascale.now = Date.now()
  }

  ShellIpc {
    target: omascale.ipcTarget
    function open(): void { omascale.open() }
    function close(): void { omascale.close() }
    function show(): void { omascale.open() }
    function hide(): void { omascale.close() }
    function toggle(): void { omascale.toggle() }
    function refresh(): string { ts.refresh(); return "ok" }
    function toggleTailscale(): string { ts.toggleRunning(); return "ok" }
    function status(): string { return ts.status.backend || "unknown" }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: omascale.bar
    iconComponent: Component {
      Item {
        OmascaleIcon {
          x: (parent.width - width) / 2
          y: (parent.height - height) / 2
          iconSize: button.iconSize
          color: omascale.barIconColor
          badgeColor: omascale.urgent
          connected: ts.running
          warning: ts.needsLogin
        }
      }
    }
    labelText: omascale.barLabel
    tooltipText: omascale.tooltip
    onPressed: function(b) {
      if (b === Qt.RightButton) ts.toggleRunning()
      else if (b === Qt.MiddleButton) ts.refresh()
      else omascale.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: omascale
    bar: omascale.bar
    open: omascale.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(600))

    content: PanelKeyCatcher {
      id: keys
      property alias flick: flick
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onMoveRequested: function(dx, dy) { omascale.moveCursor(dy) }
      onActivateRequested: { if (!omascale.cursorActive) omascale.cursorActive = true; else omascale.activate() }
      onCloseRequested: omascale.close()
      onTabRequested: function(direction) { omascale.switchPanel(direction) }
      onTextKey: function(t) {
        var k = t.toLowerCase()
        if (k === "t") ts.toggleRunning()
        else if (k === "r") ts.refresh()
        else if (k === "a") ts.openAdmin()
        else if (k === "p") ts.ping(omascale.selectedPeer)
        else if (k === "s") omascale.sshTo(omascale.selectedPeer)
        else if (k === "c" && omascale.selectedPeer) ts.copy(omascale.selectedPeer.ip)
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(10)

          PanelHero {
            id: hero
            width: parent.width
            foreground: omascale.foreground
            fontFamily: omascale.fontFamily
            iconOpacity: ts.running ? 1.0 : 0.5
            title: ts.status.selfName || "Tailscale"
            meta: !ts.installed ? strings.t("meta.missing")
              : ts.needsLogin ? strings.t("meta.login")
              : !ts.running ? strings.t("meta.stopped")
              : strings.t("meta.running").arg(ts.status.selfIp).arg(ts.status.tailnet)
            iconComponent: Component {
              OmascaleIcon {
                iconSize: Style.font.display
                color: omascale.foreground
                badgeColor: omascale.urgent
                connected: ts.running
                warning: ts.needsLogin
              }
            }
            trailingControl: Component {
              ToggleSwitch {
                id: power
                visible: ts.installed
                checked: ts.running
                busy: ts.busy
                foreground: omascale.foreground
                hasCursor: omascale.cursorActive && omascale.cursor === 0
                onHovered: function(on) { if (on) { omascale.cursorActive = true; omascale.cursor = 0 } }
                onToggled: ts.toggleRunning()

                PanelToolTip {
                  visible: power.containsMouse
                  fontFamily: omascale.fontFamily
                  text: ts.needsLogin ? strings.t("power.login") : ts.running ? strings.t("power.off") : strings.t("power.on")
                }
              }
            }
          }

          Text {
            width: parent.width
            visible: text !== ""
            textFormat: Text.PlainText
            text: ts.lastError !== "" ? ts.lastError : ts.status.health.join("\n")
            color: ts.lastError !== "" ? omascale.urgent : omascale.dim
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          PanelSeparator { foreground: omascale.foreground; visible: ts.installed }

          PanelSectionHeader {
            visible: ts.installed
            text: strings.t("section.prefs")
            foreground: omascale.foreground
            fontFamily: omascale.fontFamily
          }

          Repeater {
            model: ts.installed ? omascale.prefNames : []

            Toggle {
              required property string modelData
              required property int index
              width: column.width
              label: strings.t("pref." + modelData)
              description: strings.t("pref." + modelData + ".description")
              foreground: omascale.foreground
              fontFamily: omascale.fontFamily
              checked: ts.pref(modelData)
              hasCursor: omascale.cursorActive && omascale.cursor === index + 1
              onHasCursorChanged: if (hasCursor) omascale.ensureVisible(this)
              onHovered: function(h) { if (h) { omascale.cursorActive = true; omascale.cursor = index + 1 } }
              onClicked: ts.togglePref(modelData)
            }
          }

          PanelSeparator { foreground: omascale.foreground; visible: ts.running }

          PanelSectionHeader {
            visible: ts.running
            text: strings.tn("section.machines", ts.peers.length)
              .arg(Commons.I18n.formatNumber(ts.onlineCount)).arg(Commons.I18n.formatNumber(ts.peers.length))
            foreground: omascale.foreground
            fontFamily: omascale.fontFamily
          }

          Text {
            visible: ts.running && ts.peers.length === 0
            width: parent.width
            textFormat: Text.PlainText
            text: ts.peersLoaded ? strings.t("machines.empty") : strings.t("machines.loading")
            color: omascale.dim
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Column {
            width: parent.width
            visible: ts.running
            spacing: Style.space(2)

            Repeater {
              model: ts.running ? ts.peers : []
              delegate: PeerRow {}
            }
          }

          PanelSeparator { foreground: omascale.foreground }

          CursorSurface {
            id: adminRow
            width: parent.width
            implicitHeight: adminText.implicitHeight + Style.spacing.rowPaddingX
            foreground: omascale.foreground
            hasCursor: omascale.cursorActive && omascale.cursor === omascale.adminIndex
            onHasCursorChanged: if (hasCursor) omascale.ensureVisible(this)

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onContainsMouseChanged: if (containsMouse) { omascale.cursorActive = true; omascale.cursor = omascale.adminIndex }
              onClicked: ts.openAdmin()
            }

            Text {
              id: adminText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(10)
              textFormat: Text.PlainText
              text: "\u{F03CC}  " + strings.t("admin")
              color: omascale.foreground
              font.family: omascale.fontFamily
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("hint")
            color: omascale.dim
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
          }
        }
      }
    }
  }

  component PeerRow: CursorSurface {
    id: row
    required property var modelData
    required property int index
    readonly property var peer: modelData
    readonly property int cursorIndex: omascale.firstPeer + index
    readonly property string ping: omascale.pingText(peer)
    readonly property string traffic: omascale.trafficText(peer)
    readonly property bool hot: hasCursor || rowMouse.containsMouse

    width: parent ? parent.width : 0
    implicitHeight: content.implicitHeight + Style.spacing.rowPaddingX
    foreground: omascale.foreground
    hasCursor: omascale.cursorActive && omascale.cursor === cursorIndex
    onHasCursorChanged: if (hasCursor) omascale.ensureVisible(this)

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onContainsMouseChanged: if (containsMouse) { omascale.cursorActive = true; omascale.cursor = row.cursorIndex }
      onClicked: ts.ping(row.peer)
    }

    RowLayout {
      id: content
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: omascale.osGlyph(row.peer.os)
        color: row.peer.online ? omascale.foreground : omascale.dim
        font.family: omascale.fontFamily
        font.pixelSize: Style.font.icon
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(6)

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: row.peer.name
            color: row.peer.online ? omascale.foreground : omascale.dim
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.body
            font.bold: row.peer.link === "direct"
            elide: Text.ElideRight
          }

          Text {
            visible: row.ping !== ""
            textFormat: Text.PlainText
            text: row.ping
            color: omascale.foreground
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: row.peer.ip + "  ·  " + omascale.linkText(row.peer)
          color: omascale.dim
          font.family: omascale.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }

        Text {
          Layout.fillWidth: true
          visible: row.traffic !== ""
          textFormat: Text.PlainText
          text: row.traffic
          color: omascale.dim
          font.family: omascale.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      PanelActionButton {
        iconText: "\u{F0437}"
        tooltipText: strings.t("action.ping")
        foreground: omascale.foreground
        fontFamily: omascale.fontFamily
        opacity: row.hot ? (row.peer.online ? 1 : 0.3) : 0
        enabled: row.hot && row.peer.online
        Layout.alignment: Qt.AlignVCenter
        onClicked: ts.ping(row.peer)
      }

      PanelActionButton {
        iconText: "\u{F018D}"
        tooltipText: strings.t("action.ssh")
        foreground: omascale.foreground
        fontFamily: omascale.fontFamily
        opacity: row.hot ? (row.peer.online && row.peer.host !== "" ? 1 : 0.3) : 0
        enabled: row.hot && row.peer.online && row.peer.host !== ""
        Layout.alignment: Qt.AlignVCenter
        onClicked: omascale.sshTo(row.peer)
      }

      PanelActionButton {
        iconText: "\u{F018F}"
        tooltipText: strings.t("action.copy")
        foreground: omascale.foreground
        fontFamily: omascale.fontFamily
        opacity: row.hot ? (row.peer.ip !== "" ? 1 : 0.3) : 0
        enabled: row.hot && row.peer.ip !== ""
        Layout.alignment: Qt.AlignVCenter
        onClicked: ts.copy(row.peer.ip)
      }
    }
  }
}
