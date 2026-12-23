# ssh-claude

[![CI](https://github.com/ovflowd/ssh-claude/actions/workflows/ci.yml/badge.svg)](https://github.com/ovflowd/ssh-claude/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Run [Claude Code](https://claude.com/claude-code) on another machine from your laptop, over ssh, in
a tmux session that survives a dropped connection.

`ssh-claude` opens Claude in tmux on the host you choose and reattaches to it when you come back. A
second terminal gets a session of its own. Images you copy on your Mac can be pasted into Claude on
the remote, and the two machines can leave each other messages. It's a single bash script, and it is
an unofficial project, not affiliated with Anthropic.

## What you need

- A client with bash 3.2 or later and OpenSSH: macOS, or Linux without image paste
- A Linux host you can ssh into, with tmux and Claude Code installed
- For image paste: a macOS client, and on the host `wl-clipboard` (Wayland) or `xclip` (X11)

## Install

It's one file, so you can read it before you run it:

```sh
mkdir -p ~/.local/bin
curl -fLo ~/.local/bin/ssh-claude https://raw.githubusercontent.com/ovflowd/ssh-claude/main/bin/ssh-claude
chmod +x ~/.local/bin/ssh-claude
```

Or from a clone, which also gives you `./install.sh --uninstall`:

```sh
git clone https://github.com/ovflowd/ssh-claude.git
cd ssh-claude
./install.sh                 # into ~/.local/bin; PREFIX=/usr/local ./install.sh for elsewhere
```

Then point it at your host, an ssh destination or a `Host` alias from `~/.ssh/config`:

```console
$ ssh-claude init devbox
Wrote /Users/you/.config/ssh-claude/config
Checking devbox...
ok    tmux
ok    base64
ok    claude
ok    wl-paste (clipboard: wayland)
```

For the message bus, also install `ssh-claude` on the host, and give it a config with the host's
`BUS_NAME` and no `HOST`.

## Usage

```console
$ ssh-claude                     # Claude in the session "claude" on devbox
  ... the Wi-Fi drops, or you close the lid ...
$ ssh-claude                     # back in the same session, mid-conversation
$ ssh-claude                     # in a second terminal: "claude" is attached, so "claude-2"
$ ssh-claude --list
claude: 1 windows (created Mon Dec 14 09:12:03 2026) (attached)
claude-2: 1 windows (created Mon Dec 14 09:40:51 2026) (attached)
$ ssh-claude -- --resume         # arguments after -- go to Claude
$ ssh-claude --session review    # a session by name
```

| Option | What it does |
|---|---|
| none | Reopens this terminal tab's session, or resumes its Claude conversation if Claude was quit. In a tab without one, it reattaches the default session if nobody is attached to it and no other open tab owns it, or else the first free `claude-N` |
| `--session NAME` | Opens the session `NAME`, taking it over if another terminal has it |
| `--attach` | Takes over the default session, even if another terminal has it |
| `--new` | Opens a new session, never an existing one |
| `--list` | Lists the tmux sessions on the host |
| `--version`, `--help` | |

Everything from the first argument `ssh-claude` doesn't know, or after `--`, goes to Claude. It only
applies when the session is new: a reattach brings back Claude as it is.

### Shorter names, several hosts

`ssh-claude` is a command, so it works the same from zsh, bash or any other shell. Every setting
can also come from the environment, so a function per host is one line in `~/.zshrc` or
`~/.bashrc`:

```sh
desk() { SSH_CLAUDE_HOST=desk ssh-claude "$@"; }
gpu() { SSH_CLAUDE_CONFIG=~/.config/ssh-claude/gpu ssh-claude "$@"; }
```

## Configuration

`~/.config/ssh-claude/config` (or `$SSH_CLAUDE_CONFIG`) holds one `KEY=value` per line, and
`ssh-claude init` writes it with every key and its default. The file is read, never run as a script.
Each key can also be set as `SSH_CLAUDE_<KEY>` in the environment, which wins over the file.

| Key | Default | Effect |
|---|---|---|
| `HOST` | none | The machine to run Claude on: an ssh destination or a `Host` alias. Required |
| `SESSION_PREFIX` | `claude` | Session names: `claude`, then `claude-2`, `claude-3` |
| `REMOTE_COMMAND` | `claude` | What runs in the session, through the remote user's login shell, so aliases work |
| `SSH_OPTIONS` | none | Extra ssh options, split on spaces. Anything harder belongs in `~/.ssh/config` |
| `FORWARD_AGENT` | `no` | `yes`: forward your ssh agent, as `ssh -A` does. See [security](docs/security.md) |
| `AGENT_LINK` | `.ssh/ssh-claude-agent.sock` | Where the host keeps the default session's link to the forwarded agent, under its home; session NAME uses `….NAME.sock`. Empty: no link |
| `CLIPBOARD` | `auto` | The host's clipboard, for image paste: `auto`, `wayland`, `x11` or `none`. The session also gets that display |
| `CLIPBOARD_DISPLAY` | found on the host | The host's `WAYLAND_DISPLAY` (`wayland-1`) or X11 `DISPLAY` (`:0`) |
| `CLIPBOARD_INTERVAL` | `1.5` | Seconds between clipboard checks |
| `BUS` | `on` | `off`: `ssh-claude bus` refuses to run |
| `BUS_NAME` | the short host name | This machine's name on the bus, shown as `from:` |
| `BUS_DIR` | `.ssh-claude/bus` | Where the mailboxes live on the host, under its home |
| `BUS_POLL` | `3` | Seconds between mailbox checks while a Claude session waits for messages |
| `LOGIN_TIMEOUT` | `15` | Seconds a background login (bus, clipboard) may wait, for example on a 1Password confirmation, before it gives up. Keep it below the host's sshd `LoginGraceTime` |
| `TAB_RESUME` | `on` | `off`: a terminal tab doesn't remember its session and conversation. With `on`, `REMOTE_COMMAND` must take Claude's `--resume` and `--session-id` |

## How it works

`ssh-claude` runs one ssh command: `tmux new-session -A -D` on the host, which creates the session
or attaches to it, around your login shell running `claude`. It picks the session name first, with
a quick `tmux list-sessions`. After ssh exits it resets the terminal modes Claude turned on (mouse,
keyboard protocol, bracketed paste), which a dropped connection would leave behind.

- **Text copy** from the remote works without `ssh-claude`: tmux passes it to your terminal with
  OSC 52 when `set -s set-clipboard on` is in the host's `~/.tmux.conf`.
- **Image paste**: while a session is open on a Mac, a background loop copies PNG images between
  the Mac's clipboard and the host's Wayland or X11 clipboard, both ways, over one shared ssh
  connection. The session gets the host's `WAYLAND_DISPLAY` or `DISPLAY`, so Claude can read that
  clipboard: paste with Ctrl+V as you would locally.
- **Agent forwarding**: a tmux session keeps the `SSH_AUTH_SOCK` of the connection that started it,
  which is gone after a reattach. Each connection repoints its session's own link to its agent, and
  the session uses the link, so signing commits and `git push` keep working.
- **The bus**: a mailbox per name in `~/.ssh-claude/bus/` on the host, so a Claude on your laptop and
  the one on the host can leave each other messages:

```console
laptop$ ssh-claude bus send devbox "The tests on main fail on macOS, can you check?"
sent
devbox$ ssh-claude bus inbox devbox
--- 20261214T101503-4821.msg
from: laptop
time: 2026-12-14T10:15:03+0100

The tests on main fail on macOS, can you check?
```

`send` reads the message from stdin when you give none, `inbox` prints the messages and moves them
to `read/`, and `peek` counts them. On the host, and inside a session, `ssh-claude bus` reads the
local mailboxes; elsewhere it reaches them over ssh.

An address is a machine, `devbox`, or one of its sessions, `devbox/claude-2`. A message sent from
inside a session says so in its `from:` line, so a reply to that address reaches the same session.
That includes a Claude session on the laptop, which signs as `laptop/pPID` with its Claude
process's PID. A message to the host goes to its default session, or to whichever session is
running when that one isn't. A message to the laptop goes to the Claude session that last sent one
from it while that Claude runs, or else to any of them.

To have messages arrive without asking, install the hooks on each machine:

```sh
ssh-claude hooks install     # into $CLAUDE_CONFIG_DIR/settings.json, or ~/.claude/settings.json
```

Each Claude session then runs `ssh-claude bus watch` in the background, from its start and after
every turn. When a message for it arrives, the watcher hands it to Claude, which starts a turn even
if it was idle. `ssh-claude hooks uninstall` takes them out again. They need `jq`, and Claude Code
with `asyncRewake` hooks.

[docs/how-it-works.md](docs/how-it-works.md) has the details, and [docs/security.md](docs/security.md)
what the clipboard, the bus and agent forwarding expose.

## Something not working?

[docs/troubleshooting.md](docs/troubleshooting.md) covers the usual problems. To report a bug, see
[CONTRIBUTING.md](CONTRIBUTING.md#reporting-a-problem), and for a security problem,
[SECURITY.md](SECURITY.md).

## Development

```sh
tests/run.sh                          # the tests, with fake ssh, tmux and claude
FAKE_LOGIN_SHELL=zsh tests/run.sh     # the same, with zsh as the host's login shell
shellcheck bin/ssh-claude install.sh tests/run.sh tests/fakes/*
```

The tests need no host, no network and no Claude account. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE). Claude Code is Anthropic's, under [Anthropic's terms](https://www.anthropic.com/legal/consumer-terms),
and you need your own account. "Claude" is a trademark of Anthropic, PBC.
