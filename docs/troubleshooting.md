# Troubleshooting

Run `ssh-claude init HOST --force` again first: it checks the host for tmux, Claude and the
clipboard tools.

## `could not reach HOST`

`ssh-claude` runs plain `ssh HOST`, so `ssh HOST true` has to work first, without questions. Keys,
ports, users and jump hosts belong in `~/.ssh/config`.

## `claude: command not found` in the session

The session runs `$SHELL -lic REMOTE_COMMAND`. Check what that finds:

```sh
ssh HOST '$SHELL -lic "command -v claude"'
```

If Claude is installed somewhere your login shell doesn't add to `PATH`, set `REMOTE_COMMAND` to
its full path.

## The terminal prints escape codes after a disconnect

`ssh-claude` resets the terminal when ssh exits. If ssh was killed instead (a closed tab, `kill -9`),
run `reset`.

## Arguments to Claude did nothing

They apply only when the session is new. A reattach brings back the Claude that is running. Use
`--new`, or quit Claude in the session first.

## Signing or `git push` fails on the host after a reattach

Check that the connection forwards an agent: `FORWARD_AGENT=yes`, or `ForwardAgent yes` in
`~/.ssh/config`. Then, in the session:

```sh
echo "$SSH_AUTH_SOCK"   # ~/.ssh/ssh-claude-agent.sock, or ~/.ssh/ssh-claude-agent.NAME.sock in session NAME
ssh-add -l
```

If your shell startup files on the host set `SSH_AUTH_SOCK` themselves, for example to a local
agent, they win over the link. Make them skip that when `SSH_CLAUDE_SESSION` is set.

## Image paste doesn't work

- It needs a macOS client. Linux clients have no image sync yet.
- In the session, `echo $WAYLAND_DISPLAY $DISPLAY` must print the host's display. If it prints
  nothing, the session was started some other way: quit Claude there and open it with ssh-claude.
- On the host, `wl-paste --list-types` or `xclip -selection clipboard -t TARGETS -o` must work from an
  ssh login. A Wayland host needs a running desktop session for your user.
- If the host has several Wayland displays, set `CLIPBOARD_DISPLAY=wayland-1`, or `:1` for X11.
- A host with no desktop session of yours, such as a server or a desk where someone else is logged
  in, has no clipboard to paste from. Give it a headless X server that is always there: install
  Xvfb and `xauth`, run it as a user service, and set `CLIPBOARD=x11` and `CLIPBOARD_DISPLAY=:99`
  in the client's config. Then open a new session, because a session keeps the display it started
  with. With `loginctl enable-linger` it runs without a login:

  ```ini
  # ~/.config/systemd/user/xvfb-clipboard.service, then: systemctl --user enable --now xvfb-clipboard
  [Unit]
  Description=Headless X display :99 for ssh-claude image paste

  [Service]
  ExecStartPre=/bin/sh -c 'xauth -f "$HOME/.Xauthority" add :99 . "$(mcookie)"'
  ExecStart=/usr/bin/Xvfb :99 -nolisten tcp -auth %h/.Xauthority -screen 0 640x480x24
  Restart=on-failure

  [Install]
  WantedBy=default.target
  ```

  The cookie in `~/.Xauthority` keeps other users on the host out of that clipboard.

## Copying text from Claude doesn't reach the Mac

That's tmux, not `ssh-claude`: add `set -s set-clipboard on` to the host's `~/.tmux.conf`, run
`tmux source ~/.tmux.conf`, and allow clipboard access in your terminal's settings.

## Messages don't arrive by themselves

- Run `ssh-claude hooks install` on that machine, then start Claude again: hooks load when a session
  starts.
- `ps ax | grep 'bus watch'` should show one watcher per Claude session. If there is none, run
  `ssh-claude bus watch` in a terminal: it waits, and prints the next message for it.
- A message to the machine goes to its default session while that one runs. Send to
  `NAME/SESSION` to reach another one.
- Claude reads the message but doesn't act on it: it came from the bus, not from you, and Claude
  treats it that way. See [security](security.md#the-bus).

## `ssh-claude bus` asks nothing and fails

The bus logs in in the background, with `BatchMode=yes`, so it never asks for a password. It needs a
key, or an agent, that logs in without questions, or a confirmation (1Password) given within
`LOGIN_TIMEOUT` seconds. After a failed login, background logins pause for up to 15 minutes, and
the error says for how long. `ssh-claude --list` logs in at the terminal and ends the pause.

## The host refuses every ssh connection (`Connection closed`, `kex_exchange_identification`)

sshd may be refusing your address after too many unfinished or failed logins: look for
`PerSourcePenalties` or `drop connection ... penalty` in its log (`journalctl -u sshd`). Older
ssh-claude versions logged in again every few seconds when a key waited for a confirmation; update
on every client, and the penalty runs out by itself within minutes. If several clients reach the
host through one address, such as a VPN exit node or a NAT, they share the penalty. Connect to the
host's own VPN address instead, or exempt the trusted range on the host with
`PerSourcePenaltyExemptList`.
