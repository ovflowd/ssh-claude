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

The bus uses `BatchMode=yes`, so it never asks for a password. It needs a key, or an agent, that
logs in without questions.
