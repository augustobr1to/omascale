# Changelog

## 1.2.1

- Right-to-left languages (Arabic, Hebrew, Persian, Urdu): the machine rows and the labelled lines now mirror instead of overlapping. Widths come from the row rather than from positions, and labels are anchored to the leading edge.
- A test keeps the panel free of explicit positions so this stays fixed.

## 1.2.0

- The bar icon gets its badge when this machine's key is about to expire, and the tooltip says so.
- Copy chooser: `c` or the copy button offers IPv4, IPv6, name and DNS name. Pick with a click, a digit, or the arrows and Enter.
- Details: `i` or the chevron shows a machine's DNS name, IPv6, owner, tags, routes, exit-node offer, SSH kind, date added and key expiry.
- Network: a section with what `tailscale netcheck` finds (UDP, NAT type, port mapping, IPv6, nearest relay and its latency). `n` runs it again.
- New commands: `details`, `copy` and `netcheck`.

## 1.1.0

- Ping all: a header button or `Shift+P` measures every online machine, four at a time, then orders the list fastest first.
- SSH uses Tailscale SSH on machines that run it. New settings: `sshUser` and `sshMode`.
- Gliff: press `m` to mark a Linux machine so its Gliff button shows (saved in `gliffHosts`). `g` now works on any Linux machine, and Gliff takes the `sshUser` too.
- Key expiry: a machine whose key expires within two weeks, or already has, says so. So does the panel for this machine's own key.
- New command: `pingAll`.

## 1.0.0

First release.

- Bar icon: the Tailscale mark, with a slash when Tailscale is off and a badge when the device needs logging in. Left click opens the panel, right click turns Tailscale on or off, middle click refreshes.
- Panel: on/off and admin console buttons, one block per machine (link type, latency, traffic, last seen), and tiles for accept routes, tailnet DNS and shields up.
- Quick actions on a machine: ping, SSH in a terminal, copy IP, and Gliff remote desktop on machines that look like Omarchy.
- Search, shown on tailnets with more than eight machines. At most 40 machines are drawn at once.
- When Tailscale refuses a change because the user isn't its operator, the panel offers to fix that through a password prompt.
- Commands for scripts and key bindings: `toggle`, `up`, `down`, `toggleTailscale`, `refresh`, `status`, `ping`, `set`, `search` and `demo`.
- Optional bar label (`label` setting), off by default.
- Light polling while the panel is closed, with a watchdog for polls that hang.
- English and Portuguese.
