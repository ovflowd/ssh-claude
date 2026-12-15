## What changes, and why

## How I tested it

- [ ] `tests/run.sh` and `FAKE_LOGIN_SHELL=zsh tests/run.sh` pass
- [ ] `shellcheck bin/ssh-claude install.sh tests/run.sh tests/fakes/*` is clean
- [ ] A behavior change has a test and a line in the README or `docs/`
- [ ] Tried against a real host, if the change touches ssh, tmux, the clipboard or the bus
