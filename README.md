# Omascale

Tailscale in the [Omarchy](https://omarchy.org) bar, focused on how each machine is reached.

- **Bar icon**: the Tailscale mark, drawn natively in the theme color like Omarchy's own widget, with nothing beside it. It dims and gets a slash when Tailscale is off, and a badge when the device needs logging in. Left click opens the panel, right click turns Tailscale on or off, and middle click refreshes.
- **Header**: the name, this machine and its IP, and two buttons: open the admin console, and turn Tailscale on or off (or log in when the device needs authorizing).
- **Machines**: one block each, with how traffic gets there right now (direct with the endpoint, relayed through a DERP region or a peer, or idle), a latency bar after a ping, the traffic so far, and when an offline machine was last seen. Direct machines sort first.
- **Quick actions** on each machine: **Gliff** remote desktop (on machines that look like Omarchy), **SSH** in a terminal, **ping** (`tailscale ping` latency and route), and **copy IP**.
- **Preferences**: tiles for accept routes, tailnet DNS and shields up, applied with `tailscale set`.

It complements Omarchy's built-in Tailscale widget (exit nodes, Taildrop and account switching) rather than replacing it.

## Keyboard

| Key | Action |
| --- | --- |
| `j` / `k`, arrows | move |
| `Enter` | activate the row (switch, preference, ping a machine, admin) |
| `p` | ping the selected machine |
| `s` | SSH into the selected machine |
| `g` | open Gliff remote desktop to the selected Omarchy machine |
| `c` | copy the selected machine's IP |
| `t` | turn Tailscale on or off |
| `r` | refresh |
| `a` | open the admin console |
| `Esc` | close |

## Install

```bash
omarchy plugin add https://github.com/augustobr1to/omascale --enable
omarchy bar put augustobr1to.omascale --section right
```

Requires the `tailscale` CLI, with your user set as operator so it can run without sudo: `sudo tailscale set --operator=$USER`. Copying needs `wl-copy`, and the Gliff action needs `gliff` (part of Omarchy) on both machines.

A machine counts as Omarchy when it runs Linux and its host name contains "omarchy", because Tailscale doesn't report the distribution.

## Settings

| Setting | Default | What it does |
| --- | --- | --- |
| `label` | `Off` | Optional text beside the bar icon: `Machine` (this machine's name), `Tailnet`, `Online` (for example 3/5) or `Title` (Omascale). |
| `refreshIntervalSec` | `30` | How often status is read while the panel is closed. |

While the panel is closed, only this machine's own state is read (`tailscale status --json --peers=false`). While it's open, the full status refreshes every 4 seconds.

What's planned is in [TODO.md](TODO.md).

## Safety

Machine names come from other devices on your tailnet, so the plugin treats them as untrusted. They're only ever shown as plain text. Every command runs as an argv list, never through a shell. Before a host or IP is passed to `ssh`, `gliff`, `tailscale ping` or `wl-copy`, it's checked against a strict pattern. `tests/` covers this, including markup-shaped names.

## Develop

```bash
node --test tests/
omarchy plugin validate .
omarchy agent look plugin .
```

A checkout symlinked into `~/.config/omarchy/plugins/` isn't hot-reloaded, so run `omarchy-restart-shell` after edits.

## License

MIT
