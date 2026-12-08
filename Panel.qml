import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Omascale: Tailscale from the bar, focused on how each machine is reached.
//
// The bar shows the icon alone. The panel carries the name and follows the
// composition of Omarchy's agents panel: a hero with square buttons in its
// corner, one block per machine (name, quick actions, then labelled lines
// for link, latency and traffic), and a grid of tiles for the daemon
// preferences.
//
// Keyboard: j/k or arrows move, Enter activates, p ping, P ping all, s SSH,
// g Gliff, m mark for Gliff, c copy (then a digit or Enter), i details,
// n network check, / search, t on/off, r refresh, a admin console, Esc closes.
Panel {
  id: omascale
  moduleName: "augustobr1to.omascale"
  ipcTarget: "augustobr1to.omascale"
  manageIpc: false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property color track: Style.selectedFillFor(foreground, accent)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property real labelColumnRatio: 0.3

  // One flat cursor over everything focusable, top to bottom: the two hero
  // buttons, each machine, then the preference tiles.
  readonly property var prefs: [
    { name: "acceptRoutes", glyph: "\u{F046A}" },
    { name: "acceptDns", glyph: "\u{F01D6}" },
    { name: "shieldsUp", glyph: "\u{F0498}" }
  ]
  readonly property int adminIndex: 0
  readonly property int sweepIndex: 1
  readonly property int powerIndex: 2
  readonly property int firstPeer: 3
  // The machines on screen: the search query's matches, capped so a huge
  // tailnet builds a screenful of rows rather than all of them.
  property string query: ""
  // After "ping all" the list is ordered fastest first, until the panel
  // closes. The order is taken once the sweep ends, so rows don't jump
  // around while answers are still arriving.
  property bool latencySorted: false
  readonly property var orderedPeers: !ts.running ? []
    : latencySorted ? Model.sortByLatency(ts.peers, ts.pings) : ts.peers
  readonly property var filtered: Model.filterPeers(orderedPeers, query, 40)
  // The machine whose copy chooser is open, and the chip the cursor is on.
  property string copyFor: ""
  property int copyIndex: 0
  // The machine showing its details.
  property string detailsFor: ""
  // Machines marked by hand as running Gliff (the `gliffHosts` setting).
  readonly property var marks: Model.parseMarks(setting("gliffHosts", ""))
  // This machine's own key, checked against the clock of the last poll.
  readonly property var selfKey: Model.keyStatus(ts.status.selfKeyExpiry, ts.status.selfExpired, now)
  readonly property var shownPeers: filtered.shown
  readonly property bool searchable: ts.running && ts.peers.length > 8
  readonly property int peerCount: shownPeers.length
  // Canned data instead of the real tailnet: "connected", "off", "login",
  // "large" or "expiring".
  property string demoState: ""
  readonly property int firstPref: firstPeer + peerCount
  readonly property int lastIndex: firstPref + prefs.length - 1
  property int cursor: powerIndex
  property bool cursorActive: false
  property real now: Date.now()

  readonly property var selectedPeer: cursor >= firstPeer && cursor < firstPref ? shownPeers[cursor - firstPeer] : null

  // The bar shows the icon alone by default; the name lives in the panel.
  // The widget's `label` setting can put text beside the icon: this machine's
  // name, the tailnet, how many machines are online, or the plugin's title.
  // A vertical bar has no room for text.
  readonly property string labelMode: String(setting("label", "Off"))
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
  // The badge on the icon: the device needs logging in, or its key is about
  // to lapse, which ends the same way.
  readonly property bool keyWarning: ts.installed && selfKey.state !== "ok"
  readonly property bool iconWarning: ts.needsLogin || keyWarning
  readonly property string tooltip: !ts.installed ? strings.t("meta.missing")
    : ts.needsLogin ? strings.t("tooltip.login")
    : keyWarning ? strings.t("key.self").arg(keyText(selfKey))
    : ts.running ? strings.t("tooltip.running").arg(ts.status.selfName).arg(ts.status.selfIp)
    : strings.t("tooltip.stopped")
  readonly property string powerHint: ts.needsLogin ? strings.t("power.login") : ts.running ? strings.t("power.off") : strings.t("power.on")

  function hoverAt(index) {
    cursorActive = true
    cursor = index
  }

  function peerById(id) {
    for (var i = 0; i < ts.peers.length; i++) if (ts.peers[i].id === id) return ts.peers[i]
    return null
  }

  // The copy chooser: c opens it on the selected machine, left and right
  // move, Enter or a digit copies, Esc or c puts it away.
  function toggleCopy(peer) {
    if (!peer) return
    copyFor = copyFor === peer.id ? "" : peer.id
    copyIndex = 0
  }

  function copyChoice(index) {
    var options = Model.copyOptions(peerById(copyFor))
    if (index < 0 || index >= options.length) return
    ts.copy(options[index].value)
    copyFor = ""
  }

  function toggleDetails(peer) {
    if (peer) detailsFor = detailsFor === peer.id ? "" : peer.id
  }

  function dateText(ms) {
    return ms ? new Date(ms).toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat) : ""
  }

  function moveCursor(dx, dy) {
    if (copyFor !== "") {
      if (dx !== 0) {
        var count = Model.copyOptions(peerById(copyFor)).length
        copyIndex = Math.max(0, Math.min(count - 1, copyIndex + dx))
        return
      }
      copyFor = ""
    }
    if (!cursorActive) { cursorActive = true; return }
    // The hero buttons and the tiles sit side by side, so left and right
    // step through them too.
    cursor = Math.max(0, Math.min(lastIndex, cursor + (dy !== 0 ? dy : dx)))
  }

  function activate() {
    if (copyFor !== "") { copyChoice(copyIndex); return }
    if (cursor === adminIndex) ts.openAdmin()
    else if (cursor === sweepIndex) ts.pingAll(ts.peers)
    else if (cursor === powerIndex) ts.toggleRunning()
    else if (cursor < firstPref) ts.ping(selectedPeer)
    else ts.togglePref(prefs[cursor - firstPref].name)
  }

  function sshTo(peer) {
    if (!peer || !peer.online) return
    ts.ssh(peer)
    close()
  }

  // The button only shows on machines that offer Gliff, but the key works
  // on any Linux machine: Gliff reports it itself when the other side
  // doesn't have it.
  function gliffTo(peer) {
    if (!peer || !peer.online || peer.os !== "linux") return
    ts.gliff(peer)
    close()
  }

  // Applied locally first so the panel redraws on the keypress itself; the
  // shell.json write comes back through the bar as the same value.
  function persistSettings(values) {
    var entry = { id: omascale.moduleName }
    for (var existing in omascale.settings) if (existing !== "id") entry[existing] = omascale.settings[existing]
    for (var key in values) entry[key] = values[key]
    omascale.settings = entry
    if (omascale.bar && omascale.bar.shell && typeof omascale.bar.shell.updateEntryInline === "function")
      omascale.bar.shell.updateEntryInline(omascale.moduleName, entry)
  }

  // Mark or unmark a Linux machine as running Gliff, so its button shows.
  function toggleMark(peer) {
    if (!peer || peer.os !== "linux" || peer.omarchy) return
    var next = Model.toggleMark(marks, peer.name)
    persistSettings({ gliffHosts: next.join(", ") })
    ts.flash(next.indexOf(peer.name.toLowerCase()) !== -1 ? "marked" : "unmarked")
  }

  function keyText(status) {
    if (status.state === "expired") return strings.t("key.expired")
    if (status.days < 1) return strings.t("key.today")
    return strings.tn("key.days", status.days).arg(Commons.I18n.formatNumber(status.days))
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
    if (ts.pingingIds[peer.id] === true) return strings.t("ping.running")
    var p = ts.pings[peer.id]
    if (!p) return ""
    if (!p.ok) return strings.t("ping.failed")
    var ms = Commons.I18n.formatNumber(p.ms)
    return p.direct ? strings.t("ping.direct").arg(ms) : strings.t("ping.relay").arg(ms).arg(p.via)
  }

  // Where a latency lands on the bar: full at 200 ms and beyond.
  function pingFraction(peer) {
    var p = peer ? ts.pings[peer.id] : null
    return p && p.ok ? Math.max(0.03, Math.min(1, p.ms / 200)) : 0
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
    cursor = powerIndex
    latencySorted = false
    copyFor = ""
    if (panel.loadedContent) panel.loadedContent.flick.contentY = 0
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  } else if (panel.loadedContent) {
    // A query must not survive the panel: reopening to a silently filtered
    // list looks like machines are missing.
    panel.loadedContent.search.text = ""
  }
  onLastIndexChanged: if (cursor > lastIndex) cursor = lastIndex
  // The chooser belongs to the machine under the cursor.
  onCursorChanged: if (copyFor !== "" && (!selectedPeer || selectedPeer.id !== copyFor)) copyFor = ""

  Service {
    id: ts
    settings: omascale.settings
    panelOpen: omascale.opened
    demo: omascale.demoState
    peersWanted: omascale.labelMode === "Online" && !omascale.vertical
    onStatusChanged: omascale.now = Date.now()
    onSweepFinished: omascale.latencySorted = true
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
    function up(): string { ts.setRunning(true); return "ok" }
    function down(): string { ts.setRunning(false); return "ok" }
    // set acceptRoutes|acceptDns|shieldsUp true|false
    function set(name: string, value: string): string {
      if (value !== "true" && value !== "false") return "value must be true or false"
      return ts.setPref(name, value === "true") ? "ok" : "refused"
    }
    // demo connected|off|login|large|expiring shows canned data; demo "" goes back to real.
    function demo(kind: string): string {
      omascale.demoState = ["connected", "off", "login", "large", "expiring"].indexOf(kind) !== -1 ? kind : ""
      return omascale.demoState || "real"
    }
    // Filter the machine list, as typing in the search field does.
    function search(text: string): string {
      omascale.query = text
      if (panel.loadedContent) panel.loadedContent.search.text = text
      return String(omascale.peerCount)
    }
    function status(): string { return ts.status.backend || "unknown" }
    // Ping a machine by name, for scripts and key bindings. Needs the
    // machine list, so it answers "unknown" until the panel has been opened.
    // Mark or unmark a Linux machine as running Gliff, by name.
    function mark(name: string): string {
      for (var i = 0; i < ts.peers.length; i++) {
        if (ts.peers[i].name === name) {
          omascale.toggleMark(ts.peers[i])
          return Model.offersGliff(ts.peers[i], omascale.marks) ? "gliff shown" : "gliff hidden"
        }
      }
      return "unknown"
    }
    // Show or hide a machine's details, by name.
    function details(name: string): string {
      for (var i = 0; i < ts.peers.length; i++) {
        if (ts.peers[i].name === name) { omascale.toggleDetails(ts.peers[i]); return omascale.detailsFor !== "" ? "shown" : "hidden" }
      }
      return "unknown"
    }
    // copy <machine> <ipv4|ipv6|name|dns>
    function copy(name: string, what: string): string {
      for (var i = 0; i < ts.peers.length; i++) {
        if (ts.peers[i].name !== name) continue
        var options = Model.copyOptions(ts.peers[i])
        for (var o = 0; o < options.length; o++) {
          if (options[o].kind === what) return ts.copy(options[o].value) ? "ok" : "nothing to copy"
        }
        return "this machine has no " + what
      }
      return "unknown"
    }
    // Open or close the copy chooser on a machine, by name.
    function chooser(name: string): string {
      for (var i = 0; i < omascale.shownPeers.length; i++) {
        if (omascale.shownPeers[i].name !== name) continue
        omascale.hoverAt(omascale.firstPeer + i)
        omascale.toggleCopy(omascale.shownPeers[i])
        return omascale.copyFor !== "" ? "open" : "closed"
      }
      return "unknown"
    }
    function netcheck(): string { ts.runNetcheck(true); return "ok" }
    function pingAll(): string { ts.pingAll(ts.peers); return ts.sweeping ? "ok" : "nothing to ping" }
    function ping(name: string): string {
      for (var i = 0; i < ts.peers.length; i++) {
        if (ts.peers[i].name === name) { ts.ping(ts.peers[i]); return "ok" }
      }
      return "unknown"
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: omascale.bar
    iconComponent: Component {
      Item {
        OmascaleIcon {
          anchors.centerIn: parent
          iconSize: button.iconSize
          color: omascale.barIconColor
          badgeColor: omascale.urgent
          connected: ts.running
          warning: omascale.iconWarning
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
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(620))

    content: PanelKeyCatcher {
      id: keys
      property alias flick: flick
      property alias search: search
      blocked: search.activeFocus
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onMoveRequested: function(dx, dy) { omascale.moveCursor(dx, dy) }
      onActivateRequested: { if (!omascale.cursorActive) omascale.cursorActive = true; else omascale.activate() }
      onCloseRequested: { if (omascale.copyFor !== "") omascale.copyFor = ""; else omascale.close() }
      onTabRequested: function(direction) { omascale.switchPanel(direction) }
      onTextKey: function(t) {
        // Shift+P sweeps the tailnet; plain p pings the selected machine.
        if (t === "P") { ts.pingAll(ts.peers); return }
        if (omascale.copyFor !== "" && /^[1-9]$/.test(t)) { omascale.copyChoice(parseInt(t, 10) - 1); return }
        var k = t.toLowerCase()
        if (k === "t") ts.toggleRunning()
        else if (k === "r") ts.refresh()
        else if (k === "a") ts.openAdmin()
        else if (k === "p") ts.ping(omascale.selectedPeer)
        else if (k === "s") omascale.sshTo(omascale.selectedPeer)
        else if (k === "g") omascale.gliffTo(omascale.selectedPeer)
        else if (k === "m") omascale.toggleMark(omascale.selectedPeer)
        else if (k === "c") omascale.toggleCopy(omascale.selectedPeer)
        else if (k === "i") omascale.toggleDetails(omascale.selectedPeer)
        else if (k === "n") ts.runNetcheck(true)
        else if (k === "/" && search.visible) search.forceActiveFocus()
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
          spacing: Style.space(14)

          PanelHero {
            id: hero
            width: parent.width
            foreground: omascale.foreground
            fontFamily: omascale.fontFamily
            iconOpacity: ts.running ? 1.0 : 0.5
            title: "Omascale"
            meta: !ts.installed ? strings.t("meta.missing")
              : ts.needsLogin ? strings.t("meta.login")
              : !ts.running ? strings.t("meta.stopped")
              : strings.t("meta.running").arg(ts.status.selfName).arg(ts.status.selfIp)
            iconComponent: Component {
              OmascaleIcon {
                iconSize: Style.font.display
                color: omascale.foreground
                badgeColor: omascale.urgent
                connected: ts.running
                warning: omascale.iconWarning
              }
            }
            trailingControl: Component {
              Row {
                spacing: Style.space(6)

                HeroButton {
                  fontFamily: omascale.fontFamily
                  glyph: "\u{F03CC}"
                  tooltip: strings.t("admin")
                  hasCursor: omascale.cursorActive && omascale.cursor === omascale.adminIndex
                  onHovered: omascale.hoverAt(omascale.adminIndex)
                  onClicked: ts.openAdmin()
                }

                HeroButton {
                  visible: ts.running
                  fontFamily: omascale.fontFamily
                  glyph: "\u{F0437}"
                  tooltip: strings.t("sweep")
                  opacity: ts.sweeping ? 0.5 : 1
                  hasCursor: omascale.cursorActive && omascale.cursor === omascale.sweepIndex
                  onHovered: omascale.hoverAt(omascale.sweepIndex)
                  onClicked: ts.pingAll(ts.peers)
                }

                PowerButton {
                  visible: ts.installed
                  on: ts.running
                  tooltip: omascale.powerHint
                  opacity: ts.busy ? 0.5 : 1
                  hasCursor: omascale.cursorActive && omascale.cursor === omascale.powerIndex
                  onHovered: omascale.hoverAt(omascale.powerIndex)
                  onClicked: ts.toggleRunning()
                }
              }
            }
          }

          // One status line: a confirmation, else an error, else whatever
          // Tailscale's own health check is warning about.
          Text {
            width: parent.width
            visible: text !== ""
            textFormat: Text.PlainText
            text: ts.flashKey !== "" ? strings.t("status." + ts.flashKey)
              : ts.lastError !== "" ? ts.lastError : ts.status.health.join("\n")
            color: ts.flashKey === "" && ts.lastError !== "" ? omascale.urgent : omascale.dim
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          // This machine's own key is about to lapse, which would drop it
          // off the tailnet until someone logs in again.
          Text {
            width: parent.width
            visible: ts.installed && omascale.selfKey.state !== "ok"
            textFormat: Text.PlainText
            text: strings.t("key.self").arg(omascale.keyText(omascale.selfKey))
            color: omascale.urgent
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          // Tailscale refused a change because this user isn't its operator.
          // One click asks polkit to fix that.
          Rectangle {
            id: operatorRow
            visible: ts.needsOperator
            width: parent.width
            implicitHeight: operatorText.implicitHeight + Style.space(20)
            radius: Style.cornerRadius
            color: Util.alpha(omascale.urgent, operatorMouse.containsMouse ? 0.22 : 0.12)

            Text {
              id: operatorText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.margins: Style.space(12)
              textFormat: Text.PlainText
              text: strings.t("operator.needed")
              color: omascale.foreground
              font.family: omascale.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }

            MouseArea {
              id: operatorMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: ts.fixOperator()
            }
          }

          PanelSeparator { foreground: omascale.foreground; visible: ts.running }

          Text {
            visible: ts.running && ts.peers.length === 0
            width: parent.width
            textFormat: Text.PlainText
            text: ts.peersLoaded ? strings.t("machines.empty") : strings.t("machines.loading")
            color: omascale.dim
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          TextField {
            id: search
            visible: omascale.searchable
            width: parent.width
            foreground: omascale.foreground
            placeholderText: strings.t("search.placeholder")
            // The field can disappear while a query is typed; a filter with
            // no visible box would look like missing machines.
            onVisibleChanged: if (!visible && text !== "") text = ""
            onTextChanged: {
              omascale.query = text
              flick.contentY = 0
            }
            onAccepted: {
              if (omascale.peerCount > 0) omascale.hoverAt(omascale.firstPeer)
              keys.forceActiveFocus()
            }
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                if (event.key === Qt.Key_Down && omascale.peerCount > 0) omascale.hoverAt(omascale.firstPeer)
                keys.forceActiveFocus()
                event.accepted = true
              } else if (event.key === Qt.Key_Escape) {
                if (search.text !== "") search.text = ""
                else keys.forceActiveFocus()
                event.accepted = true
              }
            }
          }

          Text {
            visible: ts.running && ts.peers.length > 0 && omascale.peerCount === 0
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("machines.noMatch")
            color: omascale.dim
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Column {
            width: parent.width
            visible: omascale.peerCount > 0
            spacing: Style.space(18)

            Repeater {
              model: omascale.shownPeers
              delegate: MachineBlock {}
            }
          }

          Text {
            visible: omascale.filtered.hidden > 0
            width: parent.width
            textFormat: Text.PlainText
            text: strings.tn("machines.more", omascale.filtered.hidden).arg(Commons.I18n.formatNumber(omascale.filtered.hidden))
            color: omascale.dim
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignHCenter
          }

          PanelSeparator { foreground: omascale.foreground; visible: networkSection.visible }

          // How this machine reaches the outside: the reason its links come
          // out direct or relayed.
          Column {
            id: networkSection
            visible: ts.running && ts.netcheck.ok
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              text: strings.t("section.network")
              foreground: omascale.foreground
              fontFamily: omascale.fontFamily
              bottomPadding: Style.space(4)
            }

            ValueRow {
              visible: ts.netcheck.captive
              label: strings.t("net.captive")
              value: strings.t("net.captive.yes")
              alarming: true
            }

            ValueRow {
              label: strings.t("net.udp")
              value: ts.netcheck.udp ? strings.t("net.udp.yes") : strings.t("net.udp.no")
              alarming: !ts.netcheck.udp
            }

            ValueRow {
              label: strings.t("net.nat")
              value: ts.netcheck.hardNat ? strings.t("net.nat.hard") : strings.t("net.nat.easy")
            }

            ValueRow {
              label: strings.t("net.portMapping")
              value: ts.netcheck.portMapping.length > 0 ? ts.netcheck.portMapping.join(", ") : strings.t("net.none")
            }

            ValueRow {
              label: strings.t("net.ipv6")
              value: ts.netcheck.ipv6 ? strings.t("net.yes") : strings.t("net.no")
            }

            ValueRow {
              visible: ts.status.selfRelay !== ""
              label: strings.t("net.relay")
              value: ts.netcheck.relayMs >= 0
                ? strings.t("net.relay.ms").arg(ts.status.selfRelay).arg(Commons.I18n.formatNumber(ts.netcheck.relayMs))
                : ts.status.selfRelay
              fraction: ts.netcheck.relayMs >= 0 ? Math.max(0.03, Math.min(1, ts.netcheck.relayMs / 200)) : 0
            }
          }

          PanelSeparator { foreground: omascale.foreground; visible: ts.installed }

          PanelSectionHeader {
            visible: ts.installed
            text: strings.t("section.prefs")
            foreground: omascale.foreground
            fontFamily: omascale.fontFamily
          }

          Grid {
            id: tileGrid
            visible: ts.installed
            width: parent.width
            columns: omascale.prefs.length
            spacing: Style.space(10)

            Repeater {
              model: omascale.prefs

              PrefTile {
                required property var modelData
                required property int index
                width: (tileGrid.width - tileGrid.spacing * (tileGrid.columns - 1)) / tileGrid.columns
                glyph: modelData.glyph
                title: strings.t("pref." + modelData.name)
                description: strings.t("pref." + modelData.name + ".description")
                on: ts.pref(modelData.name)
                hasCursor: omascale.cursorActive && omascale.cursor === omascale.firstPref + index
                onHovered: omascale.hoverAt(omascale.firstPref + index)
                onClicked: ts.togglePref(modelData.name)
              }
            }
          }

          Text {
            width: parent.width
            topPadding: Style.space(2)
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

  // One machine: who it is and what you can do with it, then how it is
  // reached. The name warms to the accent under the pointer or the cursor.
  component MachineBlock: Column {
    id: block
    required property var modelData
    required property int index
    readonly property var peer: modelData
    readonly property int cursorIndex: omascale.firstPeer + index
    readonly property bool hasCursor: omascale.cursorActive && omascale.cursor === cursorIndex
    readonly property bool lit: hasCursor || headMouse.containsMouse
    readonly property string ping: omascale.pingText(peer)
    readonly property string traffic: omascale.trafficText(peer)
    readonly property var key: Model.keyStatus(peer.keyExpiry, peer.expired, omascale.now)
    readonly property bool copying: omascale.copyFor === peer.id
    readonly property bool detailed: omascale.detailsFor === peer.id
    readonly property var copyOptions: copying ? Model.copyOptions(peer) : []

    width: parent ? parent.width : 0
    spacing: Style.space(8)
    onHasCursorChanged: if (hasCursor) omascale.ensureVisible(block)

    Item {
      id: head
      width: parent.width
      implicitHeight: Math.max(osIcon.implicitHeight, actions.implicitHeight)

      MouseArea {
        id: headMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: omascale.hoverAt(block.cursorIndex)
        onClicked: ts.ping(block.peer)
      }

      Text {
        id: osIcon
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: omascale.osGlyph(block.peer.os)
        color: block.peer.online ? omascale.accent : omascale.dim
        font.family: omascale.fontFamily
        font.pixelSize: Style.font.heading
      }

      Text {
        id: nameText
        anchors.left: osIcon.right
        anchors.leftMargin: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        // Widths come from the row, not from x, so right-to-left layouts
        // (which mirror anchors) get the same room.
        width: Math.max(0, Math.min(implicitWidth, parent.width - osIcon.width - Style.space(10) - actions.width - Style.space(8)))
        textFormat: Text.PlainText
        text: block.peer.name
        color: block.lit ? omascale.accent : omascale.foreground
        opacity: block.peer.online ? 1 : 0.55
        font.family: omascale.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }

      Text {
        anchors.left: nameText.right
        anchors.leftMargin: Style.space(8)
        anchors.baseline: nameText.baseline
        width: Math.max(0, Math.min(implicitWidth, parent.width - osIcon.width - Style.space(10) - nameText.width - Style.space(8) - actions.width - Style.space(8)))
        textFormat: Text.PlainText
        text: block.peer.ip
        color: omascale.dim
        font.family: omascale.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }

      Row {
        id: actions
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        // Remote desktop, offered only on machines that look like Omarchy.
        PanelActionButton {
          visible: Model.offersGliff(block.peer, omascale.marks)
          iconText: ""
          fontFamily: "omarchy"
          tooltipText: strings.t("action.gliff")
          foreground: omascale.accent
          hoverColor: omascale.accent
          enabled: block.peer.online && block.peer.host !== ""
          opacity: enabled ? 1 : 0.3
          onHovered: function(h) { if (h) omascale.hoverAt(block.cursorIndex) }
          onClicked: omascale.gliffTo(block.peer)
        }

        PanelActionButton {
          iconText: "\u{F018D}"
          tooltipText: strings.t("action.ssh")
          foreground: omascale.foreground
          hoverColor: omascale.accent
          fontFamily: omascale.fontFamily
          enabled: block.peer.online && block.peer.host !== ""
          opacity: enabled ? 1 : 0.3
          onHovered: function(h) { if (h) omascale.hoverAt(block.cursorIndex) }
          onClicked: omascale.sshTo(block.peer)
        }

        PanelActionButton {
          iconText: "\u{F0437}"
          tooltipText: strings.t("action.ping")
          foreground: omascale.foreground
          hoverColor: omascale.accent
          fontFamily: omascale.fontFamily
          enabled: block.peer.online
          opacity: enabled ? 1 : 0.3
          onHovered: function(h) { if (h) omascale.hoverAt(block.cursorIndex) }
          onClicked: ts.ping(block.peer)
        }

        PanelActionButton {
          iconText: "\u{F018F}"
          tooltipText: strings.t("action.copy")
          foreground: omascale.foreground
          hoverColor: omascale.accent
          fontFamily: omascale.fontFamily
          enabled: block.peer.ip !== ""
          opacity: enabled ? 1 : 0.3
          onHovered: function(h) { if (h) omascale.hoverAt(block.cursorIndex) }
          onClicked: { omascale.hoverAt(block.cursorIndex); omascale.toggleCopy(block.peer) }
        }

        PanelActionButton {
          iconText: block.detailed ? "\u{F0143}" : "\u{F0140}"
          tooltipText: strings.t("action.details")
          foreground: omascale.foreground
          hoverColor: omascale.accent
          fontFamily: omascale.fontFamily
          onHovered: function(h) { if (h) omascale.hoverAt(block.cursorIndex) }
          onClicked: omascale.toggleDetails(block.peer)
        }
      }
    }

    // What to copy, as chips: click one, or use the arrows, Enter and the
    // digits.
    Flow {
      visible: block.copying
      width: parent.width
      spacing: Style.space(6)

      Repeater {
        model: block.copyOptions

        Rectangle {
          id: chip
          required property var modelData
          required property int index
          readonly property bool hot: chipMouse.containsMouse || omascale.copyIndex === index
          implicitWidth: chipText.implicitWidth + Style.space(16)
          implicitHeight: chipText.implicitHeight + Style.space(10)
          radius: Style.cornerRadius
          color: Util.alpha(hot ? omascale.accent : omascale.foreground, hot ? 0.16 : 0.05)

          Text {
            id: chipText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("copy.chip").arg(Commons.I18n.formatNumber(chip.index + 1)).arg(strings.t("copy." + chip.modelData.kind))
            color: chip.hot ? omascale.accent : omascale.foreground
            font.family: omascale.fontFamily
            font.pixelSize: Style.font.caption
          }

          MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: omascale.copyIndex = chip.index
            onClicked: omascale.copyChoice(chip.index)
          }

          PanelToolTip {
            visible: chipMouse.containsMouse
            fontFamily: omascale.fontFamily
            text: chip.modelData.value
          }
        }
      }
    }

    ValueRow {
      label: strings.t("row.link")
      value: omascale.linkText(block.peer)
    }

    ValueRow {
      visible: block.ping !== ""
      label: strings.t("row.latency")
      value: block.ping
      fraction: omascale.pingFraction(block.peer)
    }

    ValueRow {
      visible: block.traffic !== ""
      label: strings.t("row.traffic")
      value: block.traffic
    }

    ValueRow {
      visible: block.key.state !== "ok"
      label: strings.t("row.key")
      value: omascale.keyText(block.key)
      alarming: true
    }

    // Details, opened with i or the chevron.
    ValueRow {
      visible: block.detailed && block.peer.dns !== ""
      label: strings.t("row.dns")
      value: block.peer.dns
    }

    ValueRow {
      visible: block.detailed && block.peer.ip6 !== ""
      label: strings.t("row.ipv6")
      value: block.peer.ip6
    }

    ValueRow {
      visible: block.detailed && block.peer.owner !== ""
      label: strings.t("row.owner")
      value: block.peer.owner
    }

    ValueRow {
      visible: block.detailed && block.peer.tags.length > 0
      label: strings.t("row.tags")
      value: block.peer.tags.join(", ")
    }

    ValueRow {
      visible: block.detailed && block.peer.routes.length > 0
      label: strings.t("row.routes")
      value: block.peer.routes.join(", ")
    }

    ValueRow {
      visible: block.detailed && block.peer.exitNodeOption
      label: strings.t("row.exitNode")
      value: strings.t("exitNode.offered")
    }

    ValueRow {
      visible: block.detailed
      label: strings.t("row.ssh")
      value: block.peer.tailscaleSsh ? strings.t("ssh.tailscale") : strings.t("ssh.openssh")
    }

    ValueRow {
      visible: block.detailed && block.peer.created > 0
      label: strings.t("row.created")
      value: omascale.dateText(block.peer.created)
    }

    ValueRow {
      visible: block.detailed && block.peer.keyExpiry > 0 && block.key.state === "ok"
      label: strings.t("row.key")
      value: strings.t("key.until").arg(omascale.dateText(block.peer.keyExpiry))
    }
  }

  // The hero's power square. Like HeroButton, but it holds the accent while
  // Tailscale is on, so the state reads without hovering.
  component PowerButton: Rectangle {
    id: power
    signal clicked()
    signal hovered()
    property bool on: false
    property bool hasCursor: false
    property string tooltip: ""
    readonly property bool hot: powerMouse.containsMouse || hasCursor
    implicitWidth: Style.space(34)
    implicitHeight: implicitWidth
    radius: Style.cornerRadius
    color: Util.alpha(on ? omascale.accent : omascale.dim, on ? 0.16 : 0.12)
    border.width: hot ? Math.max(1, Style.hoverBorderWidth) : 0
    border.color: omascale.accent

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "\u{F0425}"
      color: power.on || power.hot ? omascale.accent : omascale.dim
      font.family: omascale.fontFamily
      font.pixelSize: Style.font.heading
    }

    MouseArea {
      id: powerMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: power.hovered()
      onClicked: power.clicked()
    }

    PanelToolTip {
      visible: powerMouse.containsMouse
      fontFamily: omascale.fontFamily
      text: power.tooltip
    }
  }

  // A labelled line: what it is on the left, its reading on the right, and
  // a bar between them when the reading has a measure.
  component ValueRow: Item {
    id: valueRow
    property string label: ""
    property string value: ""
    property real fraction: 0
    property bool alarming: false
    width: parent ? parent.width : 0
    implicitHeight: Math.max(rowLabel.implicitHeight, rowValue.implicitHeight)

    Text {
      id: rowLabel
      anchors.left: parent.left
      width: parent.width * omascale.labelColumnRatio
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: valueRow.label
      color: omascale.foreground
      font.family: omascale.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Item {
      visible: valueRow.fraction > 0
      anchors.left: rowLabel.right
      anchors.right: rowValue.left
      anchors.rightMargin: Style.space(20)
      anchors.verticalCenter: parent.verticalCenter
      height: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))

      Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: omascale.track
      }

      Rectangle {
        height: parent.height
        radius: height / 2
        width: parent.width * valueRow.fraction
        color: omascale.foreground
        Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      }
    }

    Text {
      id: rowValue
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, parent.width * (1 - omascale.labelColumnRatio) - (valueRow.fraction > 0 ? Style.space(120) : 0))
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: valueRow.value
      color: valueRow.alarming ? omascale.urgent : omascale.dim
      font.family: omascale.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
  }

  // A preference as a tile: its glyph and name on a soft square that warms
  // to the accent on hover. Switched on, it stays tinted with its glyph in
  // the accent; switched off, the glyph goes grey.
  component PrefTile: Rectangle {
    id: tile
    signal clicked()
    signal hovered()
    property string glyph: ""
    property string title: ""
    property string description: ""
    property bool on: false
    property bool hasCursor: false
    readonly property bool hot: hasCursor || tileMouse.containsMouse
    implicitHeight: tileBody.implicitHeight + Style.space(20)
    radius: Style.cornerRadius
    color: hot || on ? Util.alpha(omascale.accent, hot ? 0.2 : 0.12) : Util.alpha(omascale.foreground, 0.05)
    onHasCursorChanged: if (hasCursor) omascale.ensureVisible(tile)

    Row {
      id: tileBody
      anchors.centerIn: parent
      spacing: Style.space(8)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: tile.glyph
        color: tile.on ? omascale.accent : omascale.dim
        font.family: omascale.fontFamily
        font.pixelSize: Style.font.heading
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: tile.title
        color: tile.hot ? omascale.accent : omascale.foreground
        opacity: tile.on || tile.hot ? 1 : 0.7
        font.family: omascale.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
      }
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: tile.hovered()
      onClicked: tile.clicked()
    }

    PanelToolTip {
      visible: tileMouse.containsMouse
      fontFamily: omascale.fontFamily
      text: (tile.on ? strings.t("pref.on") : strings.t("pref.off")).arg(tile.description)
    }
  }
}
