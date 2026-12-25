# How it works

## Sessions

Before it connects, `ssh-claude` runs `tmux list-sessions` on the host and picks a name:

1. `--session NAME` and `--attach` use that name, or `SESSION_PREFIX`, and take the session over
   from any other terminal (`tmux new-session -D`).
2. `--new` takes the first of `claude`, `claude-2`, `claude-3`... with no session at all.
3. Otherwise, without arguments for Claude, a terminal tab gets its own session back: reattached if
   it still runs with nobody attached (the connection dropped), or started again with
   `claude --resume ID` on the tab's conversation if it has ended (Claude was quit).
4. Otherwise it takes the first of those names that has no session, or a session nobody is
   attached to, skipping the sessions of other open tabs. A second terminal gets `claude-2` instead
   of stealing the first.

### Terminal tabs

`TAB_RESUME=on` (the default) ties a session and its Claude conversation to the terminal tab that
opened it. A tab is its tty and the process that leads it (the tab's shell, or `login` on macOS),
so the key lasts as long as the tab, and a new tab that reuses the tty is a new tab. The client
keeps one record per tab in `~/.local/state/ssh-claude/tabs/`: the session's name and a random
token. Records of closed tabs are removed the next time `ssh-claude` runs. `SSH_CLAUDE_TAB_KEY`
names the tab instead, for a terminal where the tty doesn't identify it.

The host keeps the tab's conversation id in `~/.ssh-claude/tabs/TOKEN`. A new session starts
Claude with `--session-id`, and writes that id there. With [the bus hooks](#delivery-without-asking)
installed on the host, the `SessionStart` hook writes the id again whenever Claude starts a new
conversation in that session (`/clear`, `/resume`), so the tab resumes the conversation it showed
last; without them it resumes the one the session started with. A resume whose conversation was
never saved, because Claude was quit before the first message, starts that id afresh. Ids unused
for 30 days are removed.

Then it runs, on the host, `tmux -u new-session -A -D -s NAME` with your login shell around
`REMOTE_COMMAND` and Claude's arguments: `$SHELL -lic 'claude ...'`. The login shell loads your
`PATH` and aliases, so `REMOTE_COMMAND` can be an alias. Inside the session `SSH_CLAUDE_SESSION`
holds its name, and `COLORTERM=truecolor` and `CLAUDE_CODE_TMUX_TRUECOLOR=1` give Claude its full
colors through tmux. `-u` makes tmux use UTF-8 whatever the host's locale says.

Every command `ssh-claude` sends runs in `sh -c`, so the host's login shell only has to pass one
quoted string along, whether it is bash, zsh or another. Arguments are quoted with single quotes,
so nothing in them is expanded on the host.

## Terminal modes

Claude Code turns on the kitty keyboard protocol, mouse reporting, focus events and bracketed
paste. When the connection drops, nothing turns them off, and the local shell starts to receive
escape codes for every key and mouse move. After ssh exits, `ssh-claude` turns those modes off,
leaves the alternate screen, shows the cursor and discards the input the terminal had already sent.

## Agent forwarding

A tmux session keeps the environment of the connection that created it, so after a reattach its
`SSH_AUTH_SOCK` points at a socket that is gone. When the connection has a forwarded agent, it
points the session's link at its own socket, and the session uses the link. Commit signing,
`git push` and `gh` keep working after a reattach.

Each session has its own link: `AGENT_LINK` (`~/.ssh/ssh-claude-agent.sock`) for the default
session, and `~/.ssh/ssh-claude-agent.NAME.sock` for a session called NAME. One shared link would
follow the latest window, and closing that window would leave every other session's link pointing
at a socket that is gone. A session has one client at a time, so its link always belongs to the
connection attached to it.

A job that outlives its connection, such as `claude --bg`, can be left holding a link whose socket
is gone. So each connection with a forwarded agent also points every such dead link at its own
socket. Links that still work are left alone.

`FORWARD_AGENT=yes` adds `-A` to that connection only. `ForwardAgent yes` in `~/.ssh/config` works
too, and the link is made either way. The other connections (the bus, the clipboard loop, the
session lookup) pass `-a`, which wins over both, as they never use the agent.

## The shared connection

Everything but the session itself (the session lookup, `--list`, the bus and the clipboard loop)
runs over one ssh connection to the host, shared by every `ssh-claude` process and Claude session
on the machine (`ControlMaster`, with its socket in `~/.local/state/ssh-claude/`). So they log in
once between them, and a key that needs a confirmation, such as one in 1Password, asks once. The
connection stays open for 10 minutes after its last use.

Those commands never log in by themselves (`ProxyCommand=false` makes them fail if the shared
connection has just closed). The connection is opened in one place, by one process at a time:

- At the terminal (`ssh-claude`, `--list`, `init`), the login can ask questions and takes as long
  as it needs.
- In the background (the bus, the clipboard loop), nobody may be there to confirm a key, so the
  login runs with `BatchMode=yes` and gives up after `LOGIN_TIMEOUT` seconds. After it fails, every
  background login on the machine pauses: 30 seconds, then twice as long after each failure, up to
  15 minutes. A login that succeeds, from the terminal or the background, ends the pause.

Without this, a watcher per Claude session and the clipboard loop each logged in again every few
seconds while the key waited for a confirmation. sshd counts every unfinished or failed login
against the client's address (`PerSourcePenalties`, `MaxStartups`), and soon refuses every
connection from it, for everyone behind the same address, such as a VPN exit node.

## Image clipboard

On a macOS client, `ssh-claude` starts a background loop for as long as ssh runs. Every
`CLIPBOARD_INTERVAL` seconds it:

1. asks macOS for the clipboard's types with `osascript`. If it holds a PNG image that it did not
   hold before, it sends the image to the host's clipboard, with `wl-copy` or `xclip`;
2. asks the host for its clipboard's types. If the host has a PNG image that differs from the last
   one it saw, it puts it on the Mac's clipboard.

Claude reads a pasted image from the host's clipboard with `wl-paste` or `xclip`, and those need
the display, which a session started over ssh doesn't have. So `ssh-claude` also exports
`WAYLAND_DISPLAY` (with `XDG_RUNTIME_DIR`) or `DISPLAY` in the session it starts. `CLIPBOARD=none`
leaves both out.

Each check is a command on [the shared connection](#the-shared-connection). With `CLIPBOARD=auto` the loop first checks the host for a Wayland socket and `wl-paste`,
then for an X11 socket and `xclip`, and stops if it finds neither. Without `CLIPBOARD_DISPLAY` it
takes `WAYLAND_DISPLAY` from the first `wayland-N` socket in `XDG_RUNTIME_DIR`, or else the first
X11 display whose socket in `/tmp/.X11-unix` is yours. Another user's display, such as a second
desktop session on the same machine, would refuse the connection, and its clipboard isn't yours.

Only images are synced. Text goes the other way through tmux with OSC 52, with
`set -s set-clipboard on` in the host's `~/.tmux.conf`, and a terminal that accepts it (iTerm2
needs "Applications in terminal may access clipboard"). Pasting text into Claude is ordinary
typing, so it needs nothing.

A Linux client has no image sync yet.

## The bus

Each name has a directory under `~/BUS_DIR/` on the host. `send` writes the message to a hidden
file and renames it to `TIMESTAMP-PID.msg`, so `inbox` never reads half a message. The message
travels base64-encoded, so quotes and newlines arrive intact. The directories are made with
`umask 077`.

A session's own mailbox is `NAME/sessions/SESSION/`. `send` signs a message `from: NAME/SESSION`
inside a session started by ssh-claude, `from: NAME/pPID` from any other Claude Code session, with
the PID of its Claude process (`CLAUDE_PID`), and `from: NAME` outside Claude. Reading a message moves it to
`read/` first, and only the reader whose `mv` succeeds prints it, so two readers never get the same
message.

`ssh-claude bus` works on the host's own files when it has no `HOST`, or runs inside a session
(`SSH_CLAUDE_SESSION` is set). Elsewhere it runs the same commands over
[the shared connection](#the-shared-connection), opened in the background, so it fails instead of
asking for a password, and fails at once while background logins pause.

### Delivery without asking

`ssh-claude hooks install` adds `ssh-claude bus watch` to Claude Code's `SessionStart` and `Stop`
hooks, as an `asyncRewake` hook: it runs in the background, and when it exits with code 2, Claude
Code shows its output to Claude and starts a turn, even in an idle session.

The watcher checks every `BUS_POLL` seconds:

- the session's own mailbox: its ssh-claude session, or `pPID` for any other Claude session;
- on the host, the machine's mailbox, if this is the default session (`SESSION_PREFIX`) or that
  session isn't running. So a message to the machine reaches one session, and the default one
  first;
- on a client, the machine's mailbox, if this Claude session was the last to send a message from
  the client (`send` records it in `NAME/default`), or that Claude has ended, or none has sent yet.
  A client may run several Claude sessions, and without this a message to the client went to
  whichever watcher polled first, not to the one in the conversation. The session that takes the
  machine's mail also takes what was left for Claude sessions that have ended, so a reply sent
  after a restart isn't lost.

When it finds messages, it takes them, prints them and exits 2. The next `Stop` starts a new
watcher. A lock per Claude session, under `$TMPDIR/ssh-claude-watch-UID/`, keeps it to one
watcher, and the watcher exits when its Claude process does. On a client, the checks run over
[the shared connection](#the-shared-connection), and a failed check is tried again at the next one.
While background logins pause, a check costs nothing on the host: it fails without connecting.
