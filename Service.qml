import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// Talks to the tailscale CLI. Every command goes in as an argv list, never
// through a shell, so nothing a peer calls itself can become a command.
//
// Polling: a slow, light refresh (`--peers=false`) keeps the bar icon honest
// while the panel is closed (refreshIntervalSec, default 30s). The status
// JSON grows with the tailnet, and the icon only needs this machine's own
// state. While the panel is open, or the bar label counts machines, the full
// status is read, every few seconds with the panel up.
Item {
  id: root
  visible: false

  property var settings: ({})
  property bool panelOpen: false
  // Set when something outside the panel needs the machine list too.
  property bool peersWanted: false

  readonly property bool fullWanted: panelOpen || peersWanted
  readonly property int idleInterval: {
    var s = Number(settings && settings.refreshIntervalSec)
    return Math.max(5, Math.min(3600, isFinite(s) && s > 0 ? s : 30)) * 1000
  }

  property bool installed: true
  // This machine and the backend; replaced on every successful poll.
  property var status: Model.parseStatus("")
  // The machine list, from the last full poll. Only reassigned when its
  // content changed, so a poll that found nothing new rebuilds no rows.
  property var peers: []
  property bool peersLoaded: false
  property string _peersSig: "[]"
  property var prefs: Model.parsePrefs("")
  property string lastError: ""

  // Pings in flight and their latest result, by peer id.
  property var pings: ({})
  property string pingingId: ""
  // Exit and stream-finished have no guaranteed order, so the ping keeps
  // the id it was started for apart from the "in flight" flag.
  property string pingTarget: ""
  property string actionStderr: ""
  property bool actionStderrDone: false
  property int actionExit: -1
  property bool _statusFull: false
  property bool _pendingFull: false

  // A switch flips the instant it is clicked; this holds the requested
  // state until the next status read confirms or undoes it.
  property int wantRunning: -1
  property var wantPrefs: ({})

  readonly property bool running: wantRunning === -1 ? status.running : wantRunning === 1
  readonly property bool needsLogin: status.needsLogin
  readonly property bool busy: actionProc.running
  readonly property int onlineCount: {
    var n = 0
    for (var i = 0; i < peers.length; i++) if (peers[i].online) n++
    return n
  }

  function pref(name) {
    return wantPrefs[name] !== undefined ? wantPrefs[name] === true : prefs[name] === true
  }

  function refresh() {
    if (!installed) { if (!whichProc.running) whichProc.running = true; return }
    if (statusProc.running) {
      // A light poll in flight can't answer a request for the machine list;
      // run a full one as soon as it lands.
      if (fullWanted && !_statusFull) _pendingFull = true
    } else {
      _statusFull = fullWanted
      statusProc.command = _statusFull
        ? ["tailscale", "status", "--json"]
        : ["tailscale", "status", "--json", "--peers=false"]
      statusProc.running = true
      watchdog.restart()
    }
    if (panelOpen && !prefsProc.running) prefsProc.running = true
  }

  function publishPeers(next) {
    var sig = JSON.stringify(next)
    peersLoaded = true
    if (sig === _peersSig) return
    _peersSig = sig
    peers = next
  }

  function runAction(command) {
    if (command.length === 0 || actionProc.running) return false
    lastError = ""
    actionStderr = ""
    actionStderrDone = false
    actionExit = -1
    actionProc.command = command
    actionProc.running = true
    return true
  }

  function toggleRunning() {
    if (needsLogin) { login(); return }
    var next = !running
    if (runAction(["tailscale", next ? "up" : "down"])) wantRunning = next ? 1 : 0
  }

  function login() {
    if (status.authUrl !== "") Quickshell.execDetached(["xdg-open", status.authUrl])
    else runAction(["tailscale", "up"])
  }

  function setPref(name, value) {
    if (runAction(Model.setCommand(name, value))) {
      var next = {}
      for (var k in wantPrefs) next[k] = wantPrefs[k]
      next[name] = value
      wantPrefs = next
    }
  }

  function togglePref(name) { setPref(name, !pref(name)) }

  function ping(peer) {
    var command = Model.pingCommand(peer)
    if (command.length === 0 || pingProc.running) return
    pingingId = peer.id
    pingTarget = peer.id
    pingProc.command = command
    pingProc.running = true
  }

  function ssh(peer) {
    var command = Model.sshCommand(peer)
    if (command.length > 0) Quickshell.execDetached(command)
  }

  function gliff(peer) {
    var command = Model.gliffCommand(peer)
    if (command.length > 0) Quickshell.execDetached(command)
  }

  function copy(text) {
    var value = String(text || "")
    if (value !== "") Quickshell.execDetached(["wl-copy", "--", value])
  }

  function openAdmin() {
    Quickshell.execDetached(["xdg-open", "https://login.tailscale.com/admin/machines"])
  }

  function settleAction() {
    if (actionExit === -1 || !actionStderrDone) return
    lastError = actionExit === 0 ? "" : (actionStderr || ("tailscale exited with " + actionExit))
  }

  onFullWantedChanged: if (fullWanted) refresh()

  Timer {
    interval: root.panelOpen ? 4000 : root.idleInterval
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  // After a fresh boot the first poll usually lands before tailscaled has
  // connected, which would leave the icon stale for a whole interval. Poll
  // quickly until Tailscale is up, or give up after about 30 seconds.
  Timer {
    property int ticks: 0
    interval: 2000
    repeat: true
    running: true
    onTriggered: {
      ticks++
      if (root.status.running || root.status.needsLogin || !root.installed || ticks >= 15) { running = false; return }
      root.refresh()
    }
  }

  // tailscale can hang on a network that is coming and going, and a poll
  // that never exits would stop every later one from starting. Reap it.
  Timer {
    id: watchdog
    interval: 15000
    onTriggered: if (statusProc.running) statusProc.running = false
  }

  // The daemon takes a moment to settle after a command.
  Timer {
    id: delayedRefresh
    interval: 600
    onTriggered: root.refresh()
  }

  Process {
    id: whichProc
    command: ["which", "tailscale"]
    running: true
    onExited: function(exitCode) {
      root.installed = exitCode === 0
      if (root.installed) root.refresh()
    }
  }

  Process {
    id: statusProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseStatus(text)
        if (!parsed.ok) return
        root.status = parsed
        root.wantRunning = -1
        if (root._statusFull) root.publishPeers(parsed.peers)
      }
    }
    onExited: {
      watchdog.stop()
      if (root._pendingFull) {
        root._pendingFull = false
        Qt.callLater(root.refresh)
      }
    }
  }

  Process {
    id: prefsProc
    command: ["tailscale", "debug", "prefs"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parsePrefs(text)
        if (parsed.ok) {
          root.prefs = parsed
          root.wantPrefs = ({})
        }
      }
    }
  }

  Process {
    id: actionProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.actionStderr = String(text || "").trim().split("\n")[0].slice(0, 300)
        root.actionStderrDone = true
        root.settleAction()
      }
    }
    onExited: function(exitCode) {
      root.actionExit = exitCode
      root.settleAction()
      root.wantRunning = -1
      root.wantPrefs = ({})
      root.refresh()
      delayedRefresh.restart()
    }
  }

  Process {
    id: pingProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var next = {}
        for (var k in root.pings) next[k] = root.pings[k]
        next[root.pingTarget] = Model.parsePing(text)
        root.pings = next
      }
    }
    onExited: root.pingingId = ""
  }
}
