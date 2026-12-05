.pragma library

// Pure parsing and formatting for Omascale. No QML types in here, so the
// tests in tests/ can run this file under plain Node.
//
// Everything the tailscale CLI prints is treated as untrusted: names come
// from other machines on the tailnet. Strings are bounded, collections are
// capped, and anything that ends up in a command line is validated against
// a strict pattern first.

var MAX_PEERS = 500
var MAX_STRING = 253
var MAX_HEALTH = 8

function str(value, max) {
  var text = value === undefined || value === null ? "" : String(value)
  var limit = max || MAX_STRING
  return text.length > limit ? text.slice(0, limit) : text
}

function num(value) {
  var n = Number(value)
  return isFinite(n) && n >= 0 ? n : 0
}

function stripDot(name) {
  return str(name).replace(/\.$/, "")
}

// A host we are willing to put on an ssh command line: DNS labels only, so
// no spaces, no option-looking leading dash, no shell metacharacters.
function safeHost(value) {
  var host = stripDot(value)
  return /^[A-Za-z0-9](?:[A-Za-z0-9-]{0,62})(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,62}))*$/.test(host) ? host : ""
}

function safeIp(value) {
  var ip = str(value, 64)
  if (/^(?:\d{1,3}\.){3}\d{1,3}$/.test(ip)) return ip
  if (/^[0-9A-Fa-f:]+$/.test(ip) && ip.indexOf(":") !== -1) return ip
  return ""
}

function parseTime(value) {
  var text = str(value, 64)
  if (text === "" || text.indexOf("0001-01-01") === 0) return 0
  var ms = Date.parse(text)
  return isFinite(ms) ? ms : 0
}

// The short name a person calls the machine: the first MagicDNS label, which
// is unique on the tailnet, falling back to the host name it reported.
function peerName(raw) {
  var dns = stripDot(raw && raw.DNSName)
  var first = dns.split(".")[0]
  if (first !== "") return first
  var host = str(raw && raw.HostName)
  return host !== "" ? host : "?"
}

// How traffic to a peer travels right now.
//   offline     the control plane says it is gone
//   direct      a UDP path is established (CurAddr is set)
//   peer-relay  relayed through another node on the tailnet
//   relay       relayed through a Tailscale DERP server
//   idle        online, but no recent traffic, so no path yet
function linkKind(raw) {
  if (!raw || raw.Online !== true) return "offline"
  if (str(raw.CurAddr) !== "") return "direct"
  if (str(raw.PeerRelay) !== "") return "peer-relay"
  if (raw.Active === true && str(raw.Relay) !== "") return "relay"
  return "idle"
}

function osKind(os) {
  var o = str(os, 32).toLowerCase()
  if (o === "linux") return "linux"
  if (o === "macos") return "macos"
  if (o === "ios") return "ios"
  if (o === "android") return "android"
  if (o === "windows") return "windows"
  return "other"
}

// Tailscale reports the OS but not the distribution, so a machine counts as
// Omarchy when it is Linux and still carries Omarchy's default host name
// ("omarchy", "omarchy-desk", ...).
function looksLikeOmarchy(raw) {
  if (osKind(raw && raw.OS) !== "linux") return false
  return /omarchy/i.test(str(raw && raw.HostName)) || /omarchy/i.test(peerName(raw))
}

// An address with a prefix length, as routes are written.
function safeCidr(value) {
  var parts = str(value, 64).split("/")
  if (parts.length !== 2 || !/^\d{1,3}$/.test(parts[1])) return ""
  var ip = safeIp(parts[0])
  return ip === "" ? "" : ip + "/" + parts[1]
}

// Tags as the admin console writes them, without the "tag:" prefix.
function parseTags(raw) {
  var tags = []
  var list = Array.isArray(raw) ? raw : []
  for (var i = 0; i < list.length && tags.length < 8; i++) {
    var tag = str(list[i], 64).replace(/^tag:/, "")
    if (/^[A-Za-z0-9][A-Za-z0-9-]*$/.test(tag)) tags.push(tag)
  }
  return tags
}

// The subnets a machine routes for the tailnet: what it is allowed to carry
// beyond its own addresses. The catch-all routes mean "exit node" and are
// reported apart.
function parseRoutes(raw) {
  var routes = []
  var list = raw && Array.isArray(raw.PrimaryRoutes) ? raw.PrimaryRoutes
    : raw && Array.isArray(raw.AllowedIPs) ? raw.AllowedIPs : []
  for (var i = 0; i < list.length && routes.length < 8; i++) {
    var cidr = safeCidr(list[i])
    if (cidr === "" || /\/(32|128)$/.test(cidr) || cidr === "0.0.0.0/0" || cidr === "::/0") continue
    if (routes.indexOf(cidr) === -1) routes.push(cidr)
  }
  return routes
}

function parsePeer(raw) {
  var ips = raw && Array.isArray(raw.TailscaleIPs) ? raw.TailscaleIPs : []
  var ip = "", ip6 = ""
  for (var i = 0; i < ips.length && i < 4; i++) {
    var candidate = safeIp(ips[i])
    if (candidate === "") continue
    if (candidate.indexOf(":") === -1) { if (ip === "") ip = candidate }
    else if (ip6 === "") ip6 = candidate
  }
  // A machine with no IPv4 is still reachable, pinged and copied by its IPv6.
  if (ip === "") { ip = ip6; ip6 = "" }
  var dns = stripDot(raw && raw.DNSName)
  return {
    id: str(raw && raw.ID, 64),
    name: peerName(raw),
    dns: dns,
    host: safeHost(dns) || safeHost(raw && raw.HostName),
    ip: ip,
    ip6: ip6,
    userId: str(raw && raw.UserID, 32),
    owner: "",
    tags: parseTags(raw && raw.Tags),
    routes: parseRoutes(raw),
    exitNodeOption: !!raw && raw.ExitNodeOption === true,
    created: parseTime(raw && raw.Created),
    os: osKind(raw && raw.OS),
    online: raw && raw.Online === true,
    link: linkKind(raw),
    endpoint: str(raw && raw.CurAddr, 64),
    relay: str(raw && raw.Relay, 32),
    rx: num(raw && raw.RxBytes),
    tx: num(raw && raw.TxBytes),
    lastSeen: parseTime(raw && raw.LastSeen),
    omarchy: looksLikeOmarchy(raw),
    // The machine runs Tailscale SSH when it publishes host keys.
    tailscaleSsh: !!raw && Array.isArray(raw.sshHostKeys) && raw.sshHostKeys.length > 0,
    keyExpiry: parseTime(raw && raw.KeyExpiry),
    expired: !!raw && raw.Expired === true,
    exitNode: raw && raw.ExitNode === true
  }
}

var LINK_RANK = { direct: 0, "peer-relay": 1, relay: 2, idle: 3, offline: 4 }

function comparePeers(a, b) {
  var ra = LINK_RANK[a.link], rb = LINK_RANK[b.link]
  if (ra !== rb) return ra - rb
  return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : (a.name.toLowerCase() > b.name.toLowerCase() ? 1 : 0)
}

function emptyStatus() {
  return {
    ok: false, backend: "", running: false, needsLogin: false, authUrl: "",
    selfName: "", selfIp: "", selfRelay: "", selfKeyExpiry: 0, selfExpired: false, tailnet: "", health: [], peers: []
  }
}

function parseStatus(text) {
  var out = emptyStatus()
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return out }
  if (!data || typeof data !== "object") return out

  out.ok = true
  out.backend = str(data.BackendState, 32)
  out.running = out.backend === "Running"
  out.needsLogin = out.backend === "NeedsLogin" || out.backend === "NeedsMachineAuth"
  var url = str(data.AuthURL, 512)
  out.authUrl = /^https:\/\/[A-Za-z0-9.-]+\//.test(url) ? url : ""

  if (data.Self) {
    out.selfName = peerName(data.Self)
    var self = parsePeer(data.Self)
    out.selfIp = self.ip
    out.selfRelay = self.relay
    out.selfKeyExpiry = self.keyExpiry
    out.selfExpired = self.expired
  }
  if (data.CurrentTailnet && data.CurrentTailnet.Name) out.tailnet = str(data.CurrentTailnet.Name)

  var health = Array.isArray(data.Health) ? data.Health : []
  for (var h = 0; h < health.length && out.health.length < MAX_HEALTH; h++) {
    var line = str(health[h], 300).trim()
    if (line !== "") out.health.push(line)
  }

  var peers = []
  var map = data.Peer && typeof data.Peer === "object" ? data.Peer : {}
  for (var key in map) {
    if (peers.length >= MAX_PEERS) break
    if (map[key] && typeof map[key] === "object") peers.push(parsePeer(map[key]))
  }
  // Who each machine belongs to, from the status's own user table.
  var users = data.User && typeof data.User === "object" ? data.User : {}
  for (var p = 0; p < peers.length; p++) {
    var user = users[peers[p].userId]
    if (user && typeof user === "object") peers[p].owner = str(user.LoginName || user.DisplayName, 80)
  }
  peers.sort(comparePeers)
  out.peers = peers
  return out
}

// `tailscale debug prefs` prints the daemon's preferences as JSON.
function parsePrefs(text) {
  var out = { ok: false, acceptRoutes: false, acceptDns: false, shieldsUp: false }
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return out }
  if (!data || typeof data !== "object") return out
  out.ok = true
  out.acceptRoutes = data.RouteAll === true
  out.acceptDns = data.CorpDNS === true
  out.shieldsUp = data.ShieldsUp === true
  return out
}

// The flag `tailscale set` takes for each preference the panel toggles.
var PREF_FLAGS = { acceptRoutes: "--accept-routes", acceptDns: "--accept-dns", shieldsUp: "--shields-up" }

function setCommand(pref, value) {
  var flag = PREF_FLAGS[pref]
  if (!flag) return []
  return ["tailscale", "set", flag + "=" + (value === true ? "true" : "false")]
}

// `tailscale ping` prints one line per reply:
//   pong from host (100.x.y.z) via 203.0.113.4:41641 in 12ms
//   pong from host (100.x.y.z) via DERP(sao) in 18ms
// The last reply is the one that counts: the first usually goes over DERP
// while NAT traversal finds a direct path.
function parsePing(text) {
  var lines = String(text || "").split("\n")
  var best = null
  for (var i = 0; i < lines.length && i < 64; i++) {
    var m = /^pong from .* via (\S+) in ([0-9.]+)\s*ms/.exec(lines[i].trim())
    if (!m) continue
    var via = str(m[1], 64)
    var derp = /^DERP\(([^)]*)\)$/.exec(via)
    best = {
      ok: true,
      ms: Math.round(Number(m[2])),
      direct: !derp,
      via: derp ? str(derp[1], 32) : via
    }
  }
  return best || { ok: false, ms: 0, direct: false, via: "" }
}

// [value, unit] so the caller can localize the number.
function formatBytes(bytes) {
  var n = num(bytes)
  var units = ["B", "KB", "MB", "GB", "TB"]
  var i = 0
  while (n >= 1024 && i < units.length - 1) { n /= 1024; i++ }
  return { value: n, decimals: i === 0 || n >= 100 ? 0 : 1, unit: units[i] }
}

// How long ago a peer was last seen, in the largest whole unit.
function age(lastSeenMs, nowMs) {
  if (!lastSeenMs) return { unit: "never", count: 0 }
  var minutes = Math.floor(Math.max(0, nowMs - lastSeenMs) / 60000)
  if (minutes < 1) return { unit: "now", count: 0 }
  if (minutes < 60) return { unit: "minutes", count: minutes }
  var hours = Math.floor(minutes / 60)
  if (hours < 48) return { unit: "hours", count: hours }
  return { unit: "days", count: Math.floor(hours / 24) }
}

// A login name we are willing to put in front of an @ on a command line.
function safeUser(value) {
  var user = str(value, 32).trim()
  return /^[A-Za-z_][A-Za-z0-9_.-]*$/.test(user) ? user : ""
}

function sshTarget(peer, user) {
  var host = peer ? safeHost(peer.host) : ""
  if (host === "") return ""
  var name = safeUser(user)
  return name !== "" ? name + "@" + host : host
}

// mode "Auto" uses Tailscale SSH on machines that run it and OpenSSH on the
// rest; "Tailscale" and "OpenSSH" force one.
function sshCommand(peer, user, mode) {
  var target = sshTarget(peer, user)
  if (target === "") return []
  var viaTailscale = mode === "Tailscale" || (mode !== "OpenSSH" && peer.tailscaleSsh === true)
  var title = "--title=ssh " + safeHost(peer.host)
  return viaTailscale
    ? ["omarchy-launch-tui", title, "tailscale", "ssh", target]
    : ["omarchy-launch-tui", title, "ssh", "--", target]
}

// Machines marked by hand as running Gliff, from the `gliffHosts` setting:
// a list, or names separated by commas or spaces.
function parseMarks(setting) {
  var raw = Array.isArray(setting) ? setting : str(setting, 4096).split(/[\s,]+/)
  var marks = []
  for (var i = 0; i < raw.length && marks.length < 64; i++) {
    var name = str(raw[i], 63).toLowerCase()
    if (/^[a-z0-9]([a-z0-9-]*[a-z0-9])?$/.test(name) && marks.indexOf(name) === -1) marks.push(name)
  }
  return marks
}

function toggleMark(marks, name) {
  var list = parseMarks(marks)
  var key = parseMarks([name])[0]
  if (!key) return list
  var at = list.indexOf(key)
  if (at === -1) list.push(key)
  else list.splice(at, 1)
  return list
}

// Whether to offer Gliff on a machine: it looks like Omarchy, or it was
// marked by hand. Tailscale tells other machines only the OS and the host
// name, so there is nothing better to go on.
function offersGliff(peer, marks) {
  if (!peer || peer.os !== "linux") return false
  return peer.omarchy === true || parseMarks(marks).indexOf(String(peer.name).toLowerCase()) !== -1
}

// Gliff is Omarchy's remote desktop over SSH; it takes [user@]host. Any
// Linux machine may be tried: Gliff says so itself when the other side
// lacks it.
function gliffCommand(peer, user) {
  if (!peer || peer.os !== "linux") return []
  var target = sshTarget(peer, user)
  return target === "" ? [] : ["gliff", target]
}

// A single ping sends three so NAT traversal can find the direct path; a
// sweep of the whole tailnet sends two to stay quick.
function pingCommand(peer, quick) {
  var ip = peer ? safeIp(peer.ip) : ""
  if (ip === "") return []
  return quick
    ? ["tailscale", "ping", "--c", "2", "--timeout", "2s", "--until-direct=false", ip]
    : ["tailscale", "ping", "--c", "3", "--timeout", "3s", "--until-direct=false", ip]
}

// Fastest first; machines that didn't answer keep their order after them.
function sortByLatency(peers, pings) {
  var list = Array.isArray(peers) ? peers.slice() : []
  var rank = function(p) {
    var r = pings ? pings[p.id] : null
    return r && r.ok ? r.ms : Infinity
  }
  var indexed = list.map(function(p, i) { return { p: p, i: i, ms: rank(p) } })
  indexed.sort(function(a, b) { return a.ms !== b.ms ? a.ms - b.ms : a.i - b.i })
  return indexed.map(function(e) { return e.p })
}

// Where a node key stands: "ok", "soon" (two weeks or less left) or
// "expired". A key with no expiry date never expires.
function keyStatus(expiryMs, expired, nowMs) {
  if (expired === true) return { state: "expired", days: 0 }
  if (!expiryMs) return { state: "ok", days: 0 }
  var left = expiryMs - nowMs
  if (left <= 0) return { state: "expired", days: 0 }
  var days = Math.floor(left / 86400000)
  return { state: days <= 14 ? "soon" : "ok", days: days }
}

// The machines to draw for a search query: every word must appear in the
// name, DNS name or IP. Capped, so a tailnet of thousands builds a screenful
// of rows rather than all of them; `hidden` says how many were left out.
function filterPeers(peers, query, limit) {
  var words = str(query, 64).toLowerCase().split(/\s+/).filter(function(w) { return w !== "" })
  var max = limit > 0 ? limit : 40
  var shown = [], hidden = 0
  var list = Array.isArray(peers) ? peers : []
  for (var i = 0; i < list.length; i++) {
    var p = list[i]
    var hay = (p.name + " " + p.dns + " " + p.ip).toLowerCase()
    var match = true
    for (var w = 0; w < words.length; w++) if (hay.indexOf(words[w]) === -1) { match = false; break }
    if (!match) continue
    if (shown.length < max) shown.push(p)
    else hidden++
  }
  return { shown: shown, hidden: hidden }
}

// What can be copied about a machine, most wanted first.
function copyOptions(peer) {
  var options = []
  if (!peer) return options
  if (peer.ip) options.push({ kind: "ipv4", value: peer.ip })
  if (peer.ip6) options.push({ kind: "ipv6", value: peer.ip6 })
  if (peer.name && peer.name !== "?") options.push({ kind: "name", value: peer.name })
  if (peer.dns) options.push({ kind: "dns", value: peer.dns })
  // A machine with only an IPv6 address carries it in `ip`.
  if (options.length > 0 && options[0].value.indexOf(":") !== -1) options[0].kind = "ipv6"
  return options
}

// `tailscale netcheck --format=json`: how this machine reaches the outside,
// which is what decides whether its links can be direct.
function parseNetcheck(text) {
  var out = { ok: false, udp: false, ipv4: false, ipv6: false, hardNat: false, portMapping: [], relayMs: -1, captive: false }
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return out }
  if (!data || typeof data !== "object") return out
  out.ok = true
  out.udp = data.UDP === true
  out.ipv4 = data.IPv4 === true
  out.ipv6 = data.IPv6 === true
  // A NAT that maps each destination differently defeats hole punching.
  out.hardNat = data.MappingVariesByDestIP === true
  if (data.UPnP === true) out.portMapping.push("UPnP")
  if (data.PMP === true) out.portMapping.push("NAT-PMP")
  if (data.PCP === true) out.portMapping.push("PCP")
  out.captive = data.CaptivePortal === true
  var latency = data.RegionLatency && typeof data.RegionLatency === "object" ? data.RegionLatency[String(data.PreferredDERP)] : undefined
  var ns = Number(latency)
  if (isFinite(ns) && ns > 0) out.relayMs = Math.round(ns / 1e6)
  return out
}

// tailscaled refuses changes from a user who isn't root or its operator.
function permissionDenied(stderr) {
  return /access denied|permission denied|must be root|use 'sudo tailscale/i.test(String(stderr || ""))
}

// Makes this user the operator, through a polkit prompt.
function operatorCommand(user) {
  var name = str(user, 32)
  if (!/^[a-z_][a-z0-9_-]*\$?$/.test(name)) return []
  return ["pkexec", "tailscale", "set", "--operator=" + name]
}

// Canned data for looking at each state without a tailnet, or without
// showing a real one: documentation addresses and invented machines.
function demo(kind) {
  function machine(id, name, os, ip, over) {
    var m = {
      ID: id, HostName: name, DNSName: name + ".example.ts.net.", OS: os, UserID: 1,
      Created: "2026-03-14T09:00:00Z",
      TailscaleIPs: [ip, "fd7a:115c:a1e0::" + ip.split(".").pop()], Online: true, Active: false, CurAddr: "", Relay: "fra",
      PeerRelay: "", RxBytes: 0, TxBytes: 0, LastSeen: "0001-01-01T00:00:00Z"
    }
    for (var k in over) m[k] = over[k]
    return m
  }
  var self = machine("d0", "omarchy", "linux", "100.64.0.1", {})
  self.Relay = "fra"
  var status = {
    BackendState: "Running", Self: self, CurrentTailnet: { Name: "example.ts.net" }, Health: [], Peer: {},
    User: { "1": { LoginName: "ada@example.com" } }
  }
  if (kind === "off") status.BackendState = "Stopped"
  else if (kind === "login") { status.BackendState = "NeedsLogin"; status.AuthURL = "https://login.tailscale.com/a/demo" }
  else {
    status.Peer = {
      a: machine("d1", "omarchy-studio", "linux", "100.64.0.2", { Active: true, CurAddr: "203.0.113.20:41641", RxBytes: 48318382, TxBytes: 2516582 }),
      b: machine("d2", "nas", "linux", "100.64.0.3", { Active: true, RxBytes: 913408, TxBytes: 120832, sshHostKeys: ["ssh-ed25519 AAAA"], Tags: ["tag:server", "tag:backup"], PrimaryRoutes: ["192.168.50.0/24"], ExitNodeOption: true }),
      c: machine("d3", "macbook", "macOS", "100.64.0.4", { KeyExpiry: new Date(Date.now() + 5.5 * 86400e3).toISOString() }),
      d: machine("d4", "pixel", "android", "100.64.0.5", { Online: false, LastSeen: new Date(Date.now() - 3 * 3600e3).toISOString() })
    }
  }
  // This machine's own key about to lapse.
  if (kind === "expiring") self.KeyExpiry = new Date(Date.now() + 3.5 * 86400e3).toISOString()
  if (kind === "large") {
    // A big tailnet, for the search field and the row cap.
    for (var i = 0; i < 120; i++) {
      status.Peer["n" + i] = machine("L" + i, "node-" + (i < 10 ? "0" : "") + i, i % 3 === 0 ? "windows" : "linux", "100.64.1." + (i + 1), { Online: i % 4 !== 0 })
    }
  }
  return {
    status: JSON.stringify(status),
    prefs: JSON.stringify({ RouteAll: true, CorpDNS: true, ShieldsUp: false }),
    netcheck: JSON.stringify({
      UDP: true, IPv4: true, IPv6: false, MappingVariesByDestIP: false, UPnP: true, PMP: false, PCP: false,
      PreferredDERP: 4, RegionLatency: { "4": 23400000 }, CaptivePortal: false
    }),
    pings: kind === "off" || kind === "login" ? {} : {
      d1: { ok: true, ms: 11, direct: true, via: "203.0.113.20:41641" },
      d2: { ok: true, ms: 64, direct: false, via: "fra" }
    }
  }
}

// Node can't see `.pragma library` globals, so expose them for the tests.
if (typeof module !== "undefined") {
  module.exports = {
    safeHost: safeHost, safeIp: safeIp, peerName: peerName, linkKind: linkKind,
    parsePeer: parsePeer, parseStatus: parseStatus, parsePrefs: parsePrefs,
    setCommand: setCommand, parsePing: parsePing, formatBytes: formatBytes,
    age: age, sshCommand: sshCommand, gliffCommand: gliffCommand, safeUser: safeUser,
    parseMarks: parseMarks, toggleMark: toggleMark, offersGliff: offersGliff,
    sortByLatency: sortByLatency, keyStatus: keyStatus, copyOptions: copyOptions,
    parseNetcheck: parseNetcheck, parseRoutes: parseRoutes, parseTags: parseTags,
    filterPeers: filterPeers, permissionDenied: permissionDenied, operatorCommand: operatorCommand, demo: demo, pingCommand: pingCommand
  }
}
