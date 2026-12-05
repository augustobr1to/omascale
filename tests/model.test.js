// Run with: node --test tests/*.test.js
// Loads Model.js the way QML would, minus the `.pragma library` line.
const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const source = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8").replace(/^\.pragma library\s*/, "")
const sandbox = { module: { exports: {} } }
vm.runInNewContext(source, sandbox)
const M = sandbox.module.exports

const peer = (over) => Object.assign({
  ID: "n1", HostName: "box", DNSName: "box.tail.ts.net.", OS: "linux",
  TailscaleIPs: ["100.64.0.2", "fd7a::2"], Online: true, Active: true,
  CurAddr: "203.0.113.4:41641", Relay: "sao", PeerRelay: "",
  RxBytes: 936, TxBytes: 1368, LastSeen: "0001-01-01T00:00:00Z"
}, over)

test("link kind follows how traffic travels", () => {
  assert.equal(M.linkKind(peer()), "direct")
  assert.equal(M.linkKind(peer({ CurAddr: "" })), "relay")
  assert.equal(M.linkKind(peer({ CurAddr: "", PeerRelay: "100.64.0.9" })), "peer-relay")
  assert.equal(M.linkKind(peer({ CurAddr: "", Active: false })), "idle")
  assert.equal(M.linkKind(peer({ Online: false })), "offline")
})

test("status parses, sorts direct before offline, and caps peers", () => {
  const Peer = {}
  for (let i = 0; i < 600; i++) Peer["k" + i] = peer({ ID: "p" + i, DNSName: "m" + i + ".t.ts.net.", Online: i !== 0 })
  const s = M.parseStatus(JSON.stringify({ BackendState: "Running", Self: peer({ DNSName: "me.t.ts.net." }), Peer, Health: ["warn"] }))
  assert.equal(s.ok, true)
  assert.equal(s.running, true)
  assert.equal(s.selfName, "me")
  assert.equal(s.selfIp, "100.64.0.2")
  assert.equal(s.peers.length, 500)
  assert.equal(s.peers[0].link, "direct")
  assert.deepEqual([...s.health], ["warn"])
})

test("bad JSON is not ok and keeps the panel empty", () => {
  assert.equal(M.parseStatus("not json").ok, false)
  assert.equal(M.parseStatus("").peers.length, 0)
  assert.equal(M.parsePrefs("{").ok, false)
})

test("needs-login exposes only an https auth URL", () => {
  const ok = M.parseStatus(JSON.stringify({ BackendState: "NeedsLogin", AuthURL: "https://login.tailscale.com/a/xyz" }))
  assert.equal(ok.needsLogin, true)
  assert.equal(ok.authUrl, "https://login.tailscale.com/a/xyz")
  const bad = M.parseStatus(JSON.stringify({ BackendState: "NeedsLogin", AuthURL: "file:///etc/passwd" }))
  assert.equal(bad.authUrl, "")
})

test("markup-shaped names stay text and never reach a command line", () => {
  const evil = '<img src="https://example.invalid/t">'
  const p = M.parsePeer(peer({ DNSName: evil, HostName: evil, TailscaleIPs: ["1.2.3.4; rm -rf ~"] }))
  assert.ok(p.name.startsWith("<img"))  // shown as text, in PlainText sinks only
  assert.equal(p.host, "")              // so no SSH
  assert.equal(p.ip, "")                // and no ping or copy
  assert.deepEqual([...M.sshCommand(p)], [])
  assert.deepEqual([...M.pingCommand(p)], [])
})

test("host validation rejects option and shell shapes", () => {
  assert.equal(M.safeHost("box.tail.ts.net."), "box.tail.ts.net")
  for (const bad of ["-oProxyCommand=x", "a b", "a;b", "$(id)", "", "a..b"]) assert.equal(M.safeHost(bad), "", bad)
})

test("ssh and ping commands are argv lists", () => {
  const p = M.parsePeer(peer())
  assert.deepEqual([...M.sshCommand(p)], ["omarchy-launch-tui", "--title=ssh box.tail.ts.net", "ssh", "--", "box.tail.ts.net"])
  assert.deepEqual([...M.pingCommand(p)].slice(-1), ["100.64.0.2"])
})

test("gliff is offered only on Omarchy machines", () => {
  const omarchy = M.parsePeer(peer({ HostName: "omarchy-desk", DNSName: "omarchy-desk.t.ts.net." }))
  assert.equal(omarchy.omarchy, true)
  assert.deepEqual([...M.gliffCommand(omarchy)], ["gliff", "omarchy-desk.t.ts.net"])
  assert.equal(M.parsePeer(peer()).omarchy, false)
  assert.deepEqual([...M.gliffCommand(M.parsePeer(peer()))], [])
  // An iPhone someone named "omarchy" is not an Omarchy machine.
  assert.equal(M.parsePeer(peer({ HostName: "omarchy", OS: "iOS" })).omarchy, false)
  // A forged flag with an unsafe host still yields no command.
  assert.deepEqual([...M.gliffCommand({ omarchy: true, host: "-oProxyCommand=x" })], [])
})

test("ping takes the last reply", () => {
  const out = [
    "pong from box (100.64.0.2) via DERP(sao) in 18ms",
    "pong from box (100.64.0.2) via 203.0.113.4:41641 in 12ms"
  ].join("\n")
  const r = M.parsePing(out)
  assert.equal(r.ok, true); assert.equal(r.ms, 12); assert.equal(r.direct, true)
  const derp = M.parsePing("pong from box (100.64.0.2) via DERP(sao) in 18ms")
  assert.equal(derp.direct, false); assert.equal(derp.via, "sao")
  assert.equal(M.parsePing("ping \"100.1.1.1\" timed out").ok, false)
})

test("prefs map to tailscale set flags", () => {
  const p = M.parsePrefs(JSON.stringify({ RouteAll: true, CorpDNS: false, ShieldsUp: true }))
  assert.equal(p.acceptRoutes, true); assert.equal(p.acceptDns, false); assert.equal(p.shieldsUp, true)
  assert.deepEqual([...M.setCommand("shieldsUp", false)], ["tailscale", "set", "--shields-up=false"])
  assert.deepEqual([...M.setCommand("nope", true)], [])
})

test("bytes and ages", () => {
  assert.equal(M.formatBytes(936).unit, "B")
  const kb = M.formatBytes(1536)
  assert.equal(kb.unit, "KB"); assert.equal(kb.value, 1.5); assert.equal(kb.decimals, 1)
  const now = Date.parse("2026-12-05T12:00:00Z")
  assert.equal(M.age(0, now).unit, "never")
  assert.equal(M.age(now - 30e3, now).unit, "now")
  assert.deepEqual({ ...M.age(now - 19 * 3600e3, now) }, { unit: "hours", count: 19 })
  assert.deepEqual({ ...M.age(now - 72 * 3600e3, now) }, { unit: "days", count: 3 })
})

test("search matches every word against name, DNS name and IP, and caps rows", () => {
  const peers = M.parseStatus(M.demo("large").status).peers
  assert.equal(peers.length, 124)
  const all = M.filterPeers(peers, "", 40)
  assert.equal(all.shown.length, 40)
  assert.equal(all.hidden, 84)
  assert.deepEqual([...M.filterPeers(peers, "NODE-07", 40).shown].map((p) => p.name), ["node-07"])
  assert.equal(M.filterPeers(peers, "node 100.64.1.8", 40).shown[0].name, "node-07")
  assert.equal(M.filterPeers(peers, "nothing-here", 40).shown.length, 0)
  assert.equal(M.filterPeers(null, "x", 40).shown.length, 0)
})

test("a refused change is recognized, and the fix is a polkit command", () => {
  assert.equal(M.permissionDenied("Access denied: prefs write access denied"), true)
  assert.equal(M.permissionDenied("failed to connect to local tailscaled; permission denied"), true)
  assert.equal(M.permissionDenied("no such exit node"), false)
  assert.deepEqual([...M.operatorCommand("augusto")], ["pkexec", "tailscale", "set", "--operator=augusto"])
  for (const bad of ["", "a b", "x;id", "-rf", "$(id)"]) assert.deepEqual([...M.operatorCommand(bad)], [], bad)
})

test("demo data covers each state and never uses real addresses", () => {
  const on = M.parseStatus(M.demo("connected").status)
  assert.equal(on.running, true)
  assert.deepEqual([...on.peers].map((p) => p.link), ["direct", "relay", "idle", "offline"])
  assert.equal(on.peers[0].omarchy, true)
  assert.equal(M.parseStatus(M.demo("off").status).running, false)
  assert.equal(M.parseStatus(M.demo("login").status).needsLogin, true)
  for (const p of on.peers) assert.match(p.ip, /^100\.64\./)
  assert.equal(M.parsePrefs(M.demo("connected").prefs).acceptRoutes, true)
})
