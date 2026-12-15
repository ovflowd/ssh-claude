# Contributing

Thanks for helping. ssh-claude is a single bash script on purpose, so a change should be small too:
one change per pull request, and a behavior change comes with a test.

## Setup

```sh
git clone https://github.com/ovflowd/ssh-claude.git
cd ssh-claude
tests/run.sh
FAKE_LOGIN_SHELL=zsh tests/run.sh
shellcheck bin/ssh-claude install.sh tests/run.sh tests/fakes/*
```

The tests need no host and no network. They put fake `ssh`, `tmux`, login shell and `claude`
commands first in `PATH` (`tests/fakes/`): the fake ssh runs the "remote" command locally, through
`FAKE_LOGIN_SHELL`, and the fake `claude` writes down the arguments and environment it got. CI runs
them on Linux, and on macOS with `/bin/bash` 3.2. To do the same elsewhere:

```sh
TEST_BASH=/path/to/bash-3.2 tests/run.sh
```

## Style

- bash 3.2: no associative arrays, `mapfile`, `${var,,}` or fractional `read -t`. Expand an array
  that can be empty as `${a[@]+"${a[@]}"}`.
- Anything that runs on the host is POSIX `sh`, and every value in it is checked or quoted with `q`.
- Shellcheck has to pass, with the settings in `.shellcheckrc`. CI checks it.
- A comment says why, not what. Do not restate the code.
- Commit messages are an imperative sentence with a type, as in `fix: keep the agent link after a
  reattach`, and the body says why.

## AI assistants

If you used an AI assistant for a change, say so in the pull request. You remain responsible for
it, and for having read it.

## License of contributions

By contributing, you agree that your work is licensed under the [MIT license](LICENSE). This
project follows a [code of conduct](CODE_OF_CONDUCT.md).

## Reporting a problem

Questions and ideas are welcome as issues too. For a bug, include `ssh-claude --version`, the
client's OS and `bash --version`, the host's distribution, login shell and `tmux -V`, your config
without the host name, and what you ran and saw. For a security problem, see
[SECURITY.md](SECURITY.md).
