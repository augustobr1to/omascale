# Omascale

Tailscale in the [Omarchy](https://omarchy.org) bar, focused on how each machine is reached.

- **Bar icon**: shows whether Tailscale is up and dims when it's off. Left click opens the panel, right click turns Tailscale on or off, and middle click refreshes.
- **On/off switch**: logs you in through your browser when the device needs authorizing.
- **Preferences**: accept routes, use tailnet DNS and shields up, applied with `tailscale set`.
- **Machines**: each one shows how traffic gets there right now (direct with the endpoint, relayed through a DERP region or through a peer, or idle), the traffic so far, and when an offline machine was last seen. Direct machines sort first.
- **Per-machine actions**: **ping** (`tailscale ping` latency and route), **SSH** in a terminal, and **copy IP**.
- **Admin console**: a link at the bottom of the panel.

It complements Omarchy's built-in Tailscale widget (exit nodes, Taildrop and account switching) rather than replacing it.

## Keyboard

| Key | Action |
| --- | --- |
| `j` / `k`, arrows | move |
| `Enter` | activate the row (switch, preference, ping a machine, admin) |
| `p` | ping the selected machine |
| `s` | SSH into the selected machine |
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

Requires the `tailscale` CLI, with your user set as operator so it can run without sudo: `sudo tailscale set --operator=$USER`. Copying needs `wl-copy`.

## Settings

`refreshIntervalSec` (default 30) sets how often status is read while the panel is closed. While it's open, status refreshes every 4 seconds.

## Safety

Machine names come from other devices on your tailnet, so the plugin treats them as untrusted. They're only ever shown as plain text. Every command runs as an argv list, never through a shell. Before a host or IP is passed to `ssh`, `tailscale ping` or `wl-copy`, it's checked against a strict pattern. `tests/` covers this, including markup-shaped names.

## Develop

```bash
node --test tests/
omarchy plugin validate .
omarchy agent look plugin .
```

A checkout symlinked into `~/.config/omarchy/plugins/` isn't hot-reloaded, so run `omarchy-restart-shell` after edits.

## License

MIT
