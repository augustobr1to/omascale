# Changelog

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
