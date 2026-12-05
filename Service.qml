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
  // "connected", "off" or "login": show canned data and run nothing. For
  // previews, screenshots and looking at states that are awkward to reach.
  property string demo: ""
  readonly property bool demoing: demo !== ""

  readonly property bool fullWanted: panelOpen || peersWanted
  readonly property int idleInterval: {
    var s = Number(settings && settings.refreshIntervalSec)
    return Math.max(5, Math.min(3600, isFinite(s) && s > 0 ? s : 30)) * 1000
  }
  readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME") || ""

  property bool installed: true
  // This machine and the backend; replaced on every successful poll.
  property var status: Model.parseStatus("")
  // The machine list, from the last full poll. Only reassigned when its
  // content changed, so a poll that found nothing new rebuilds no rows.
  property var peers: []
  property bool peersLoaded: false
  property string _peersSig: "[]"
  property var prefs: Model.parsePrefs("")
  // How this machine reaches the outside, from `tailscale netcheck`. Read
  // when the panel opens, at most once every five minutes, or on request.
  property var netcheck: Model.parseNetcheck("")
  property double _netcheckAt: 0
  readonly property bool netchecking: netcheckProc.running
  property string lastError: ""
  // The last command was refused because this user isn't the operator.
  property bool needsOperator: false
  // A short confirmation ("copied"), by key; the panel translates it.
  property string flashKey: ""

  // The latest ping result by peer id, and the ids queued or in flight.
  property var pings: ({})
  property var pingingIds: ({})
  property var _pingQueue: []
  // True from "ping all" until its last answer lands.
  property bool sweeping: false
  signal sweepFinished()

  readonly property string sshUser: Model.safeUser(settings ? settings.sshUser : "")
  readonly property string sshMode: String((settings && settings.sshMode) || "Auto")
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
  readonly property bool busy: actionProc.running || operatorProc.running
  readonly property int onlineCount: {
    var n = 0
    for (var i = 0; i < peers.length; i++) if (peers[i].online) n++
    return n
  }

  function pref(name) {
    return wantPrefs[name] !== undefined ? wantPrefs[name] === true : prefs[name] === true
  }

  function flash(key) {
    flashKey = key
    flashTimer.restart()
  }

  function applyDemo() {
    // Reads `demo` itself: this runs from its change handler, before the
    // `demoing` binding has caught up.
    if (demo === "") {
      // Drop the canned data so nothing invented outlives the demo.
      status = Model.parseStatus("")
      publishPeers([])
      peersLoaded = false
      pings = ({})
      netcheck = Model.parseNetcheck("")
      _netcheckAt = 0
      Qt.callLater(refresh)
      return
    }
    var canned = Model.demo(demo)
    installed = true
    lastError = ""
    needsOperator = false
    wantRunning = -1
    wantPrefs = ({})
    status = Model.parseStatus(canned.status)
    publishPeers(status.peers)
    prefs = Model.parsePrefs(canned.prefs)
    netcheck = Model.parseNetcheck(canned.netcheck)
    pings = canned.pings
    pingingIds = ({})
  }

  function refresh() {
    if (demoing) return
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

  function runNetcheck(force) {
    if (demoing || !installed || netcheckProc.running) return
    if (!force && Date.now() - _netcheckAt < 300000) return
    netcheckProc.running = true
    netcheckWatchdog.restart()
  }

  function publishPeers(next) {
    var sig = JSON.stringify(next)
    peersLoaded = true
    if (sig === _peersSig) return
    _peersSig = sig
    peers = next
  }

  function runAction(command) {
    if (demoing || command.length === 0 || actionProc.running) return false
    lastError = ""
    actionStderr = ""
    actionStderrDone = false
    actionExit = -1
    actionProc.command = command
    actionProc.running = true
    return true
  }

  function setRunning(next) {
    if (demoing) { demo = next ? "connected" : "off"; return }
    if (needsLogin) { login(); return }
    if (next === running) return
    if (runAction(["tailscale", next ? "up" : "down"])) wantRunning = next ? 1 : 0
  }

  function toggleRunning() { setRunning(needsLogin || !running) }

  function login() {
    if (demoing) return
    if (status.authUrl !== "") Quickshell.execDetached(["xdg-open", status.authUrl])
    else runAction(["tailscale", "up"])
  }

  function setPref(name, value) {
    if (runAction(Model.setCommand(name, value))) {
      var next = {}
      for (var k in wantPrefs) next[k] = wantPrefs[k]
      next[name] = value
      wantPrefs = next
      return true
    }
    return false
  }

  function togglePref(name) { setPref(name, !pref(name)) }

  // Ask polkit to make this user the operator, so later commands work.
  function fixOperator() {
    var command = Model.operatorCommand(userName)
    if (demoing || command.length === 0 || operatorProc.running) return
    operatorProc.command = command
    operatorProc.running = true
  }

  function setPinging(id, on) {
    var next = {}
    for (var k in pingingIds) if (k !== id) next[k] = true
    if (on) next[id] = true
    pingingIds = next
  }

  function enqueuePing(peer, quick, front) {
    var command = Model.pingCommand(peer, quick)
    if (demoing || command.length === 0 || pingingIds[peer.id] === true) return false
    var job = { id: peer.id, command: command }
    var queue = _pingQueue.slice()
    if (front) queue.unshift(job)
    else queue.push(job)
    _pingQueue = queue
    setPinging(peer.id, true)
    return true
  }

  // One machine, three pings, ahead of anything a sweep has queued.
  function ping(peer) {
    if (enqueuePing(peer, false, true)) pumpPings()
  }

  // Every online machine in the list, a few at a time.
  function pingAll(list) {
    if (demoing || sweeping) return
    var queued = 0
    for (var i = 0; i < list.length && queued < 60; i++) {
      if (list[i].online && enqueuePing(list[i], true, false)) queued++
    }
    if (queued === 0) return
    sweeping = true
    pumpPings()
  }

  function pumpPings() {
    for (var i = 0; i < pingers.count; i++) {
      if (_pingQueue.length === 0) break
      var worker = pingers.objectAt(i)
      if (!worker || worker.busy) continue
      var queue = _pingQueue.slice()
      var job = queue.shift()
      _pingQueue = queue
      worker.start(job.id, job.command)
    }
    pingWatchdog.restart()
  }

  function pingFinished(id, output) {
    var next = {}
    for (var k in pings) next[k] = pings[k]
    next[id] = Model.parsePing(output)
    pings = next
    setPinging(id, false)
    pumpPings()
    if (sweeping && Object.keys(pingingIds).length === 0) {
      sweeping = false
      sweepFinished()
    }
  }

  function ssh(peer) {
    var command = Model.sshCommand(peer, sshUser, sshMode)
    if (!demoing && command.length > 0) Quickshell.execDetached(command)
  }

  function gliff(peer) {
    var command = Model.gliffCommand(peer, sshUser)
    if (!demoing && command.length > 0) Quickshell.execDetached(command)
  }

  function copy(text) {
    var value = String(text || "")
    if (value === "") return false
    if (!demoing) Quickshell.execDetached(["wl-copy", "--", value])
    flash("copied")
    return true
  }

  function openAdmin() {
    if (!demoing) Quickshell.execDetached(["xdg-open", "https://login.tailscale.com/admin/machines"])
  }

  function settleAction() {
    if (actionExit === -1 || !actionStderrDone) return
    if (actionExit === 0) { lastError = ""; needsOperator = false; return }
    needsOperator = Model.permissionDenied(actionStderr)
    lastError = needsOperator ? "" : (actionStderr || ("tailscale exited with " + actionExit))
  }

  onFullWantedChanged: if (fullWanted) refresh()
  onPanelOpenChanged: if (panelOpen && running) runNetcheck(false)
  onDemoChanged: applyDemo()
  Component.onCompleted: if (demoing) applyDemo()

  Timer {
    interval: root.panelOpen ? 4000 : root.idleInterval
    running: !root.demoing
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
      if (root.status.running || root.status.needsLogin || !root.installed || root.demoing || ticks >= 15) { running = false; return }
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

  Timer {
    id: flashTimer
    interval: 2200
    onTriggered: root.flashKey = ""
  }

  Process {
    id: whichProc
    command: ["which", "tailscale"]
    running: true
    onExited: function(exitCode) {
      if (root.demoing) return
      root.installed = exitCode === 0
      if (root.installed) root.refresh()
    }
  }

  Process {
    id: statusProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.demoing) return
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
        if (root.demoing) return
        var parsed = Model.parsePrefs(text)
        if (parsed.ok) {
          root.prefs = parsed
          root.wantPrefs = ({})
        }
      }
    }
  }

  Process {
    id: netcheckProc
    command: ["tailscale", "netcheck", "--format=json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.demoing) return
        var parsed = Model.parseNetcheck(text)
        if (!parsed.ok) return
        root.netcheck = parsed
        root._netcheckAt = Date.now()
      }
    }
    onExited: netcheckWatchdog.stop()
  }

  Timer {
    id: netcheckWatchdog
    interval: 15000
    onTriggered: if (netcheckProc.running) netcheckProc.running = false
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
    id: operatorProc
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.needsOperator = false
        root.flash("operatorSet")
      }
      root.refresh()
    }
  }

  // Four pings at a time: enough to sweep a tailnet in seconds without
  // flooding it.
  Instantiator {
    id: pingers
    model: 4
    delegate: Process {
      id: worker
      property string target: ""
      property bool busy: false
      // Exit and stream-finished have no guaranteed order; the worker is
      // free again only when both have arrived.
      property bool gotExit: false
      property bool gotOutput: false
      property string output: ""

      function start(id, command) {
        target = id
        busy = true
        gotExit = false
        gotOutput = false
        output = ""
        worker.command = command
        worker.running = true
      }

      function settle() {
        if (!busy || !gotExit || !gotOutput) return
        busy = false
        root.pingFinished(target, output)
      }

      // A ping that never returned counts as no reply.
      function abandon() {
        if (!busy) return
        if (running) running = false
        busy = false
        root.pingFinished(target, "")
      }

      stdout: StdioCollector {
        waitForEnd: true
        onStreamFinished: {
          worker.output = String(text || "")
          worker.gotOutput = true
          worker.settle()
        }
      }
      onExited: {
        gotExit = true
        settle()
      }
    }
  }

  // A ping takes ten seconds at the very most. Anything still marked busy
  // well past that is stuck, and would hold its slot forever.
  Timer {
    id: pingWatchdog
    interval: 20000
    onTriggered: {
      for (var i = 0; i < pingers.count; i++) {
        var worker = pingers.objectAt(i)
        if (worker && worker.busy) worker.abandon()
      }
    }
  }
}
