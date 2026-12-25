# Security

What `ssh-claude` exposes, so you can decide what to turn on. To report a problem, see
[SECURITY.md](../SECURITY.md).

## Agent forwarding

With a forwarded agent, anyone who is root on the host, or runs as your user there, can use your
keys for as long as you are connected: sign as you, and log in where your keys work. They can't
copy the keys. That's why `FORWARD_AGENT` is `no` unless you set it. Forward only to a host you
trust as much as your laptop, and prefer an agent that asks before each use, such as 1Password or
`ssh-add -c`.

Each session's link (`~/.ssh/ssh-claude-agent.sock` for the default session,
`~/.ssh/ssh-claude-agent.NAME.sock` for the others) points at the socket of the connection attached
to it. When you disconnect, it points at a socket that is gone, so it grants nothing until your next
connection with a forwarded agent, from any machine, takes over every such dead link. Jobs still
running in that session, such as `claude --bg`, can then use that agent. Only the session
connection forwards the agent: the bus, the clipboard loop and the session lookup connect with `-a`.

## The bus

Any process that runs as your user on the host can write to any mailbox, and read it. The bus has no
authentication beyond file permissions (`0700` directories, `0600` files). That includes Claude
itself, and anything Claude runs.

A message is text that you will likely hand to a Claude session as instructions. Read it as you
would read a message from the other machine's Claude, because that is all it is, and set `BUS=off`
if you don't use it.

With the hooks installed, a message reaches Claude without you: anything that can write to the
mailboxes can start a turn in your sessions. The watcher tells Claude the message came over the
bus and was not typed by you, and Claude Code's own permission settings still apply to whatever it
does next. If you want Claude to act on bus messages without asking you, say so in your
`CLAUDE.md`, and say from whom. Mailbox and sender names are checked against `[A-Za-z0-9._-]`, and the message
body is base64-encoded in transit, so a message can't run commands on the host.

## The clipboard

While a session is open, any PNG image you copy on the Mac goes to the host's clipboard, and
any PNG image on the host's clipboard comes to your Mac, including ones you didn't copy for Claude.
Set `CLIPBOARD=none` to turn it off.

So that Claude can read that clipboard, the session also gets the host's display. Anything Claude
runs can then use the desktop session there: read its clipboard, or open a window on its screen.
`CLIPBOARD=none` leaves the display out too. Images go through ssh and a private temporary directory that
the loop removes when it ends.

## The config file

`ssh-claude` reads its config as `KEY=value` lines and never runs it as a script. Values that reach
the host's shell are checked or quoted: `HOST` can't start with `-`, and names and paths are limited
to safe characters. `SSH_OPTIONS` goes to ssh as it is, so a `ProxyCommand` in it runs locally, as it
would in `~/.ssh/config`.
