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
  assert.deepEqual([...M.sshCommand(p, "", "Auto")], ["omarchy-launch-tui", "--title=ssh box.tail.ts.net", "ssh", "--", "box.tail.ts.net"])
  assert.deepEqual([...M.pingCommand(p)].slice(-1), ["100.64.0.2"])
})

test("gliff shows on Omarchy machines and on ones marked by hand", () => {
  const omarchy = M.parsePeer(peer({ HostName: "omarchy-desk", DNSName: "omarchy-desk.t.ts.net." }))
  assert.equal(M.offersGliff(omarchy, ""), true)
  assert.deepEqual([...M.gliffCommand(omarchy, "")], ["gliff", "omarchy-desk.t.ts.net"])
  assert.deepEqual([...M.gliffCommand(omarchy, "ana")], ["gliff", "ana@omarchy-desk.t.ts.net"])
  const box = M.parsePeer(peer())
  assert.equal(M.offersGliff(box, ""), false)
  assert.equal(M.offersGliff(box, "nas, BOX"), true)
  // An iPhone someone named "omarchy" is not offered Gliff, marked or not.
  const phone = M.parsePeer(peer({ HostName: "omarchy", DNSName: "omarchy.t.ts.net.", OS: "iOS" }))
  assert.equal(M.offersGliff(phone, "omarchy"), false)
  assert.deepEqual([...M.gliffCommand(phone, "")], [])
  // An unsafe host or user never reaches the command line.
  assert.deepEqual([...M.gliffCommand({ os: "linux", host: "-oProxyCommand=x" }, "")], [])
  assert.deepEqual([...M.gliffCommand(omarchy, "x; rm -rf ~")], ["gliff", "omarchy-desk.t.ts.net"])
})

test("marks are parsed from the setting and toggled by name", () => {
  assert.deepEqual([...M.parseMarks("nas, Studio  bad!name -x")], ["nas", "studio"])
  assert.deepEqual([...M.parseMarks(["a", "a", 7])], ["a", "7"])
  assert.deepEqual([...M.toggleMark("nas", "studio")], ["nas", "studio"])
  assert.deepEqual([...M.toggleMark("nas, studio", "NAS")], ["studio"])
  assert.deepEqual([...M.toggleMark("nas", "bad name")], ["nas"])
})

test("ssh picks Tailscale SSH where the machine runs it, and takes a user", () => {
  const plain = M.parsePeer(peer())
  const ts = M.parsePeer(peer({ sshHostKeys: ["ssh-ed25519 AAAA"] }))
  assert.equal(ts.tailscaleSsh, true)
  assert.deepEqual([...M.sshCommand(plain, "", "Auto")].slice(2), ["ssh", "--", "box.tail.ts.net"])
  assert.deepEqual([...M.sshCommand(ts, "", "Auto")].slice(2), ["tailscale", "ssh", "box.tail.ts.net"])
  assert.deepEqual([...M.sshCommand(ts, "", "OpenSSH")].slice(2), ["ssh", "--", "box.tail.ts.net"])
  assert.deepEqual([...M.sshCommand(plain, "ana", "Tailscale")].slice(2), ["tailscale", "ssh", "ana@box.tail.ts.net"])
  for (const bad of ["-oProxyCommand=x", "a b", "a@b", "$(id)"]) assert.equal(M.safeUser(bad), "", bad)
})

test("a sweep pings quicker, and results sort fastest first", () => {
  const p = M.parsePeer(peer())
  assert.ok([...M.pingCommand(p, true)].includes("2"))
  assert.ok([...M.pingCommand(p, false)].includes("3"))
  const list = [{ id: "a" }, { id: "b" }, { id: "c" }, { id: "d" }]
  const pings = { a: { ok: true, ms: 40 }, b: { ok: false, ms: 0 }, d: { ok: true, ms: 9 } }
  assert.deepEqual([...M.sortByLatency(list, pings)].map((x) => x.id), ["d", "a", "b", "c"])
  assert.equal(list[0].id, "a")
})

test("key expiry warns two weeks ahead", () => {
  const now = Date.parse("2026-12-05T12:00:00Z")
  const day = 86400e3
  assert.equal(M.keyStatus(0, false, now).state, "ok")
  assert.equal(M.keyStatus(now + 90 * day, false, now).state, "ok")
  assert.deepEqual({ ...M.keyStatus(now + 5.5 * day, false, now) }, { state: "soon", days: 5 })
  assert.equal(M.keyStatus(now + 3600e3, false, now).days, 0)
  assert.equal(M.keyStatus(now - day, false, now).state, "expired")
  assert.equal(M.keyStatus(now + 90 * day, true, now).state, "expired")
  const s = M.parseStatus(JSON.stringify({ BackendState: "Running", Self: peer({ KeyExpiry: "2026-12-10T12:00:00Z" }) }))
  assert.equal(M.keyStatus(s.selfKeyExpiry, s.selfExpired, now).state, "soon")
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

test("details: owner, tags, routes and both addresses", () => {
  const s = M.parseStatus(JSON.stringify({
    BackendState: "Running", Self: peer({ Relay: "sao" }),
    User: { "7": { LoginName: "ada@example.com" } },
    Peer: { a: peer({
      UserID: 7, Tags: ["tag:server", "tag:<b>", 5], ExitNodeOption: true,
      TailscaleIPs: ["fd7a::2", "100.64.0.2"],
      AllowedIPs: ["100.64.0.2/32", "fd7a::2/128", "192.168.1.0/24", "0.0.0.0/0", "::/0", "10.0.0.0/8; rm"]
    }) }
  }))
  const p = s.peers[0]
  assert.equal(s.selfRelay, "sao")
  assert.equal(p.owner, "ada@example.com")
  assert.deepEqual([...p.tags], ["server", "5"])
  assert.deepEqual([...p.routes], ["192.168.1.0/24"])
  assert.equal(p.exitNodeOption, true)
  assert.equal(p.ip, "100.64.0.2")
  assert.equal(p.ip6, "fd7a::2")
})

test("copy options list what the machine has, IPv4 first", () => {
  const p = M.parsePeer(peer())
  assert.deepEqual([...M.copyOptions(p)].map((o) => o.kind), ["ipv4", "ipv6", "name", "dns"])
  assert.equal(M.copyOptions(p)[3].value, "box.tail.ts.net")
  const v6only = M.parsePeer(peer({ TailscaleIPs: ["fd7a::9"] }))
  assert.deepEqual([...M.copyOptions(v6only)].map((o) => o.kind), ["ipv6", "name", "dns"])
  assert.equal(M.copyOptions(null).length, 0)
})

test("netcheck reads what decides direct links", () => {
  const n = M.parseNetcheck(JSON.stringify({
    UDP: true, IPv4: true, IPv6: false, MappingVariesByDestIP: true, UPnP: true, PMP: false, PCP: true,
    PreferredDERP: 11, RegionLatency: { "11": 106068144, "1": 171479517 }, CaptivePortal: false
  }))
  assert.equal(n.ok, true)
  assert.equal(n.udp, true)
  assert.equal(n.hardNat, true)
  assert.deepEqual([...n.portMapping], ["UPnP", "PCP"])
  assert.equal(n.relayMs, 106)
  assert.equal(M.parseNetcheck("nope").ok, false)
  assert.equal(M.parseNetcheck("{}").relayMs, -1)
})

test("the expiring demo puts this machine's key inside the warning window", () => {
  const s = M.parseStatus(M.demo("expiring").status)
  assert.equal(M.keyStatus(s.selfKeyExpiry, s.selfExpired, Date.now()).state, "soon")
})
