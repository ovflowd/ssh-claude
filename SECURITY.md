# Security policy

## Reporting a vulnerability

Please report a vulnerability privately, through
[GitHub's private vulnerability reporting](https://github.com/ovflowd/ssh-claude/security/advisories/new),
and not in a public issue. Include what you found, how to reproduce it and what it affects. You will
get an answer within a week.

If that page does not open, open an issue that only says you have a security problem to report, and
without any detail, so that a way to talk privately can be arranged.

## Scope

ssh-claude is a wrapper around ssh and tmux. In scope are problems in this repository's code, for
example a way to make it:

- run a command on the host, or locally, from a config value, an argument, a session or mailbox
  name, or a bus message;
- write files outside its config, the bus directory, the agent link and its temporary directory;
- make the bus or its temporary files readable by other users;
- forward the ssh agent when neither `FORWARD_AGENT` nor your ssh config asks for it.

Problems in OpenSSH, tmux, Claude Code, `wl-clipboard`, `xclip` or your terminal belong to those
projects. [docs/security.md](docs/security.md) explains what agent forwarding, the bus and the
clipboard expose by design.

## Supported versions

Only the latest commit on `main`.
