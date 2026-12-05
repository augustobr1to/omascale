# To do

What Omascale doesn't do yet. The first section is the gap to Omarchy's own widgets, found by comparing against `omarchy.tailscale`, `omarchy.power` and the bar README.

## Parity with official Omarchy plugins

- [ ] **Exit nodes**: pick, change and clear an exit node, including Mullvad regions with a searchable picker and recent picks.
- [ ] **Taildrop**: send files to a machine, and receive them with a notification.
- [ ] **Account switching**: list, switch and rename Tailscale profiles.
- [ ] **Operator setup**: when the user isn't the Tailscale operator, offer `pkexec tailscale set --operator=$USER` instead of failing with a permission error.
- [ ] **Login flow**: when no auth URL is known, run `tailscale up`, read the URL it prints, and open it, with a timeout and a status line.
- [ ] **Action status line**: brief confirmation after an action ("Copied", "Turning on…"), cleared by a timer.
- [ ] **Machine search**: `/` to filter machines by name, DNS name or IP.
- [ ] **Virtualized machine list**: a `ListView` instead of a `Repeater`, so a tailnet with thousands of machines stays fast (the list is capped at 500 for now).
- [ ] **Copy menu**: choose between name, DNS name, IPv4 and IPv6 instead of copying IPv4 only.
- [ ] **Right-to-left review**: check the machine rows and the icon in Arabic, Hebrew, Persian and Urdu.
- [ ] **More languages**: only English and Portuguese ship; Omarchy runs in 50.
- [ ] **Power state on the hero button**: the power button looks the same on and off; only the icon and the status line change.
- [ ] **Toggle the label from the bar**: a click gesture that cycles the `label` setting and writes it to `shell.json`, as the battery widget does for its percentage.
- [ ] **QML tests**: `tests/` only covers `Model.js`. Add offscreen tests for the panel, the cursor and the keyboard handling.

## Tailscale features nobody covers yet

- [ ] **Detect Omarchy for real**: the Gliff action appears on Linux machines whose host name contains "omarchy". Probe for `gliff-server` over SSH instead, and let the user mark machines by hand.
- [ ] **Gliff options**: user name, `--headless`, and which remote output to mirror.
- [ ] **Tailscale SSH**: use `tailscale ssh` when the target has it enabled, and let the user set the SSH user name.
- [ ] **Ping all**: measure every online machine in one go and sort by latency.
- [ ] **Continuous latency**: an optional sparkline for the selected machine.
- [ ] **Serve and Funnel**: show what this machine is sharing, and stop it.
- [ ] **Advertise**: offer this machine as an exit node or subnet router.
- [ ] **Netcheck**: show the nearest DERP region, UDP status and NAT type from `tailscale netcheck`.
- [ ] **Key expiry**: warn when this machine's key or another machine's is about to expire.
- [ ] **Machine details**: OS version, tags, owner, creation date and advertised routes.
- [ ] **Update notice**: show when a newer Tailscale client is available.
- [ ] **Notifications**: optionally announce when a chosen machine comes online or goes offline.
- [ ] **Event-driven status**: follow `tailscale debug watch-ipn` instead of polling.

## Project

- [ ] **Screenshots** in the README.
- [ ] **CI**: run `node --test` and `omarchy plugin validate` on every push.
- [ ] **Hotkey**: document a Hyprland binding for `omarchy-shell augustobr1to.omascale toggle`.
- [ ] **Shared service**: with several monitors, each bar runs its own polling; share one.
- [ ] **Hot reload for a linked checkout**: edits to a symlinked dev folder need `omarchy-restart-shell`.
