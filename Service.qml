import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// Talks to the tailscale CLI. Every command goes in as an argv list, never
// through a shell, so nothing a peer calls itself can become a command.
//
// Polling: a slow refresh keeps the bar icon honest while the panel is closed
// (refreshIntervalSec, default 30s), and a fast one keeps link state and
// traffic moving while the panel is open. Nothing else runs in the
// background.
Item {
  id: root
  visible: false

  property var settings: ({})
  property bool panelOpen: false

  readonly property int idleInterval: {
    var s = Number(settings && settings.refreshIntervalSec)
    return Math.max(5, Math.min(3600, isFinite(s) && s > 0 ? s : 30)) * 1000
  }

  property bool installed: true
  property var status: Model.parseStatus("")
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

  // A switch flips the instant it is clicked; this holds the requested
  // state until the next status read confirms or undoes it.
  property int wantRunning: -1
  property var wantPrefs: ({})

  readonly property bool running: wantRunning === -1 ? status.running : wantRunning === 1
  readonly property bool needsLogin: status.needsLogin
  readonly property bool busy: actionProc.running
  readonly property var peers: status.peers
  readonly property int onlineCount: {
    var n = 0
    for (var i = 0; i < peers.length; i++) if (peers[i].online) n++
    return n
  }

  function pref(name) {
    return wantPrefs[name] !== undefined ? wantPrefs[name] === true : prefs[name] === true
  }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
    if (panelOpen && !prefsProc.running) prefsProc.running = true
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

  Timer {
    interval: root.panelOpen ? 4000 : root.idleInterval
    running: root.installed
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  onPanelOpenChanged: if (panelOpen) refresh()

  Process {
    id: statusProc
    command: ["tailscale", "status", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseStatus(text)
        if (parsed.ok) {
          root.status = parsed
          root.wantRunning = -1
        }
      }
    }
    // A stopped daemon exits non-zero but still prints JSON; only a missing
    // binary (exit 127 from the launcher) means "not installed".
    onExited: function(exitCode) { if (exitCode === 127) root.installed = false }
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
