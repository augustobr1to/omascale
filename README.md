# Omascale

[![CI](https://github.com/augustobr1to/omascale/actions/workflows/ci.yml/badge.svg)](https://github.com/augustobr1to/omascale/actions/workflows/ci.yml)

Tailscale in the [Omarchy](https://omarchy.org) bar, focused on how each machine is reached.

<img src="preview.png" alt="The Omascale panel: four machines with link, latency and traffic, and preference tiles" width="420">

The picture uses the built-in demo data, not a real tailnet. The panel scrolls: below the machines are the Network and Preferences sections.

- **Bar icon**: the Tailscale mark, drawn natively in the theme color like Omarchy's own widget, with nothing beside it. It dims and gets a slash when Tailscale is off, and a badge when the device needs logging in or its key is about to expire. Left click opens the panel, right click turns Tailscale on or off, and middle click refreshes.
- **Header**: the name, this machine and its IP, and three buttons: open the admin console, ping all machines, and turn Tailscale on or off (or log in when the device needs authorizing). The power button stays in the accent color while Tailscale is on.
- **Machines**: one block each, with how traffic gets there right now (direct with the endpoint, relayed through a DERP region or a peer, or idle), a latency bar after a ping, the traffic so far, and when an offline machine was last seen. Direct machines sort first.
- **Quick actions** on each machine: **Gliff** remote desktop (on machines that look like Omarchy, or that you marked), **SSH** in a terminal (Tailscale SSH where the machine runs it), **ping** (`tailscale ping` latency and route), **copy** (IPv4, IPv6, name or DNS name), and **details** (DNS name, IPv6, owner, tags, routes, exit-node offer, SSH kind, date added and key expiry).
- **Ping all**: measures every online machine, four at a time, then orders the list fastest first until you close the panel.
- **Key expiry**: a machine whose key expires within two weeks, or already has, says so. The panel also warns about this machine's own key.
- **Network**: what `tailscale netcheck` finds about this machine's connection (UDP, NAT type, port mapping, IPv6, and the nearest relay with its latency). It explains why links come out direct or relayed.
- **Preferences**: tiles for accept routes, tailnet DNS and shields up, applied with `tailscale set`.
- **Search**: on a tailnet with more than eight machines, a search field filters by name, DNS name or IP. At most 40 machines are drawn at once.
- **Operator fix**: if Tailscale refuses a change because your user isn't its operator, the panel offers to set that for you through a password prompt.

It complements Omarchy's built-in Tailscale widget (exit nodes, Taildrop and account switching) rather than replacing it.

## Keyboard

| Key | Action |
| --- | --- |
| `j` / `k`, arrows | move |
| `Enter` | activate the row (switch, preference, ping a machine, admin) |
| `p` | ping the selected machine |
| `Shift+P` | ping all machines and sort by latency |
| `s` | SSH into the selected machine |
| `g` | open Gliff remote desktop to the selected Linux machine |
| `m` | mark or unmark the selected Linux machine as running Gliff |
| `c` | open the copy chooser, then a digit or Enter picks what to copy |
| `i` | show or hide the selected machine's details |
| `n` | run the network check again |
| `/` | search machines |
| `t` | turn Tailscale on or off |
| `r` | refresh |
| `a` | open the admin console |
| `Esc` | close |

## Requirements

| Dependency | Why | Notes |
| --- | --- | --- |
| Omarchy (Quattro shell) | Hosts the plugin | Uses `Quickshell`, `Quickshell.Io` and `qs.Commons` |
| `tailscale` CLI and a running `tailscaled` | Everything the panel shows and changes | Installed and logged in as usual for Tailscale on Omarchy |
| `wl-copy` | Copy | Part of `wl-clipboard`, installed with Omarchy |
| `gliff` | The Gliff action | Part of Omarchy, needed on both machines |

Nothing else is bundled or downloaded: no binaries, no installer, no build step, no third-party code.

## Install

```bash
omarchy plugin add https://github.com/augustobr1to/omascale --enable
```

That's all: the plugin works as soon as it's enabled, with no setup before or after. Optionally, choose where it sits in the bar with `omarchy bar put augustobr1to.omascale --section right`.

To get a newer version later: `omarchy plugin update augustobr1to.omascale`.

### Optional: control Tailscale from the panel

Status, machines, SSH, Gliff and copy work right away. Turning Tailscale on or off and changing preferences go through `tailscaled`, which accepts changes only from root or from the user set as its operator. If you installed Tailscale through Omarchy (`omarchy-install-service-tailscale`), you're the operator already. If not, the first change you make shows a button in the panel that sets it once, after a polkit password prompt. Nothing happens until you press it.

## Remove

```bash
omarchy plugin remove augustobr1to.omascale
```

This removes the plugin and its entry in the bar. Tailscale is left as it was: the operator setting, and any preference you changed from the panel (accept routes, tailnet DNS, shields up), stay set in `tailscaled`. Undo the preferences with `tailscale set --accept-routes=false` (and so on), and clear the operator with `tailscale set --operator=` as root, if you want.

The Gliff button shows on a Linux machine whose host name contains "omarchy", or that you marked with `m`. Tailscale tells other machines only the OS and the host name, so Omascale can't detect Omarchy or Gliff by itself.

## Settings

| Setting | Default | What it does |
| --- | --- | --- |
| `label` | `Off` | Optional text beside the bar icon: `Machine` (this machine's name), `Tailnet`, `Online` (for example 3/5) or `Title` (Omascale). |
| `refreshIntervalSec` | `30` | How often status is read while the panel is closed. |
| `sshUser` | empty | User name for SSH and Gliff. Empty uses your local user name. |
| `sshMode` | `Auto` | `Auto` uses Tailscale SSH on machines that run it and OpenSSH on the rest. `OpenSSH` and `Tailscale` force one. |
| `gliffHosts` | empty | Names of Linux machines to show the Gliff button on, separated by commas. `m` in the panel edits it. |

While the panel is closed, only this machine's own state is read (`tailscale status --json --peers=false`). While it's open, the full status refreshes every 4 seconds.

## Commands

For scripts and Hyprland key bindings, through `omarchy-shell augustobr1to.omascale <command>`:

| Command | What it does |
| --- | --- |
| `toggle`, `open`, `close` | show or hide the panel |
| `up`, `down`, `toggleTailscale` | turn Tailscale on or off |
| `status` | print the backend state, such as `Running` or `Stopped` |
| `refresh` | read the status now |
| `set <acceptRoutes\|acceptDns\|shieldsUp> <true\|false>` | change a preference |
| `ping <machine>` | ping a machine by name (once the panel has loaded the machine list) |
| `pingAll` | ping every online machine |
| `details <machine>` | show or hide a machine's details |
| `chooser <machine>` | open or close the copy chooser on a machine |
| `copy <machine> <ipv4\|ipv6\|name\|dns>` | copy something about a machine |
| `netcheck` | run the network check now |
| `mark <machine>` | mark or unmark a Linux machine as running Gliff |
| `search <text>` | filter the machine list |
| `demo <connected\|off\|login\|large\|expiring>` | show invented data instead of your tailnet; `demo ""` goes back |

A key binding for the panel, in `~/.config/hypr/bindings.lua` (pick a key that's free on your setup; `omarchy menu keybindings --print` lists the ones in use):

```lua
o.bind("SUPER + ALT + T", "Omascale", "omarchy-shell augustobr1to.omascale toggle")
```

What's planned is in [TODO.md](TODO.md), and what changed is in [CHANGELOG.md](CHANGELOG.md).

## Privileges and data

Omarchy plugins run unsandboxed, inside the shell, with your user's permissions. This is everything Omascale does with them.

**What it runs.** Every command is an argv list, never a shell string.

- Reading, on a timer or when the panel opens: `tailscale status --json`, `tailscale debug prefs`, `tailscale netcheck --format=json`, and `which tailscale`.
- Only when you ask for it: `tailscale up` and `tailscale down`, `tailscale set` for the three preferences, `tailscale ping`, `ssh` or `tailscale ssh` in a terminal (through `omarchy-launch-tui`), `gliff`, `wl-copy`, and `xdg-open` for the admin console or the login link Tailscale gives.
- With elevated rights, only after you press the button and enter your password: `pkexec tailscale set --operator=<your user>`. Nothing else uses `sudo` or `pkexec`, and no sudoers file is touched.

**What it writes.** Only its own settings in the bar configuration, when you mark a machine for Gliff with `m`. No other file, no cache and no logs. It doesn't edit your Hyprland, SSH or Tailscale configuration files.

**What it sends.** Nothing by itself: there's no telemetry and no network request of its own. Tailscale does the network work: `tailscale ping` reaches your own machines, and `tailscale netcheck` contacts Tailscale's relay (DERP) servers.

**Untrusted input.** Machine names come from other devices on your tailnet, so the plugin treats them as untrusted. They're only ever shown as plain text. Before a host or IP is passed to `ssh`, `tailscale ssh`, `gliff`, `tailscale ping` or `wl-copy`, it's checked against a strict pattern, and the user name for SSH is checked too. `tests/` covers this, including markup-shaped names.

## What has and hasn't been verified

- `tests/` covers `Model.js` (parsing, sorting, command building, input checks), the translations and the manifest, and runs in CI on every push.
- Every panel state (connected, off, needs login, a large tailnet, expiring keys) has been looked at through the built-in demo data.
- The Gliff button has been confirmed on a real machine.
- Not yet tried on a real machine: the operator fix, the login flow, the SSH button, the keys and clicks of the copy chooser and details (only their commands were tried), and the latency sort with more than one machine answering.
- Not covered by CI: the QML itself (no lint or offscreen tests yet) and right-to-left languages. See [TODO.md](TODO.md).

## Files

| File | What it is |
| --- | --- |
| `manifest.json` | Plugin id, version, settings and their defaults |
| `Panel.qml` | The bar widget and its panel |
| `Service.qml` | Talks to the `tailscale` CLI and holds the state |
| `Model.js` | Pure parsing, sorting and command building, tested in `tests/` |
| `OmascaleIcon.qml` | The bar icon |
| `i18n/` | English and Portuguese strings |
| `preview.png` | The screenshot above, also used by the plugin marketplace |

## Develop

```bash
node --test tests/*.test.js
omarchy plugin validate .
omarchy agent look plugin . --set demoState=connected   # or off, login
```

`demoState` (or the `demo` command on a running shell) swaps in invented machines, so every state can be looked at, and screenshots taken, without a tailnet.

To run your changes, push them and run `omarchy plugin update augustobr1to.omascale`. A checkout symlinked into `~/.config/omarchy/plugins/` also works, but it isn't hot-reloaded, so run `omarchy-restart-shell` after edits.

## License

MIT. Omascale is not affiliated with Tailscale Inc. or with Omarchy. The icon follows the way Omarchy's own Tailscale widget draws the Tailscale mark.
