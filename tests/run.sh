#!/usr/bin/env bash
# Runs ssh-claude against fake ssh, tmux, login shell and claude commands, so no host is needed.
# TEST_BASH picks the bash that runs ssh-claude, for example /bin/bash 3.2 on macOS.

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
CLI=$ROOT/bin/ssh-claude
BASH_UNDER_TEST=${TEST_BASH:-bash}
BASE_TMP=${TMPDIR:-/tmp}
PASS=0
FAIL=0

for v in $(env | sed -n 's/^\(SSH_CLAUDE_[A-Z_]*\)=.*/\1/p'); do unset "$v"; done
unset SSH_AUTH_SOCK WAYLAND_DISPLAY DISPLAY

setup() {
  WORK=$(mktemp -d "$BASE_TMP/ssh-claude-test.XXXXXX") || exit 1
  export FAKE_DIR=$WORK/fake HOME=$WORK/home XDG_CONFIG_HOME=$WORK/config
  export SHELL=$ROOT/tests/fakes/fakeshell PATH=$ROOT/tests/fakes:$PATH XDG_RUNTIME_DIR=$WORK/run
  export TMPDIR=$WORK/tmp SSH_CLAUDE_BUS_POLL=0.1
  mkdir -p "$FAKE_DIR" "$HOME" "$XDG_RUNTIME_DIR" "$TMPDIR"
}

teardown() {
  rm -rf "$WORK"
}

run() {
  OUT=$("$BASH_UNDER_TEST" "$CLI" "$@" 2>&1)
  RC=$?
}

config() {
  mkdir -p "$XDG_CONFIG_HOME/ssh-claude"
  printf '%s\n' "$@" >"$XDG_CONFIG_HOME/ssh-claude/config"
}

sessions() {
  printf '%s\n' "$@" >"$FAKE_DIR/sessions"
}

fail() {
  printf '  FAIL: %s\n' "$*"
  printf '    rc=%s output:\n%s\n' "$RC" "$OUT" | sed 's/^/    /'
  CURRENT_FAILED=1
}

expect_rc() { [ "$RC" = "$1" ] || fail "exit code $RC, expected $1"; }
expect_out() { [[ $OUT == *"$1"* ]] || fail "output lacks: $1"; }
expect_file_line() { grep -qxF -- "$2" "$1" 2>/dev/null || fail "$(basename "$1") lacks line: $2"; }
expect_session() {
  grep 'new-session' "$FAKE_DIR/tmux.log" | grep -q -- "-s $1 " || fail "session is not $1: $(grep new-session "$FAKE_DIR/tmux.log")"
}

t() {
  CURRENT_FAILED=0
  setup
  "$1"
  teardown
  if [ "$CURRENT_FAILED" -eq 0 ]; then
    PASS=$((PASS + 1))
    printf 'ok   %s\n' "$1"
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL %s\n' "$1"
  fi
}

test_version_and_help() {
  run --version
  expect_rc 0
  expect_out "ssh-claude "
  run --help
  expect_rc 0
  expect_out "Usage: ssh-claude"
}

test_needs_a_host() {
  run
  expect_rc 1
  expect_out "no host"
}

test_config_parsing() {
  config '# comment' '' '  HOST = "fakehost"  ' "SESSION_PREFIX='work'"
  sessions
  run
  expect_rc 0
  expect_session work
}

test_config_unknown_key() {
  config 'HOST=fakehost' 'HSOT=typo'
  run
  expect_rc 1
  expect_out "config:2: unknown key HSOT"
}

test_config_bad_value() {
  config 'HOST=fakehost' 'CLIPBOARD=wayland1'
  run
  expect_rc 1
  expect_out "CLIPBOARD must be one of"
}

test_config_line_without_equals() {
  config 'HOST fakehost'
  run
  expect_rc 1
  expect_out "config:1: expected KEY=value"
}

test_env_overrides_config() {
  config 'HOST=unreachable'
  sessions
  SSH_CLAUDE_HOST=fakehost run
  expect_rc 0
}

test_host_cannot_be_an_option() {
  SSH_CLAUDE_HOST=-oProxyCommand=x run
  expect_rc 1
  expect_out "HOST must not start with '-'"
}

test_new_default_session() {
  config 'HOST=fakehost'
  run
  expect_rc 0
  expect_session claude
  expect_file_line "$FAKE_DIR/claude.log" "session=claude"
  expect_file_line "$FAKE_DIR/claude.log" "color=truecolor"
}

test_reattaches_detached_default() {
  config 'HOST=fakehost'
  sessions 'claude 0'
  run
  expect_session claude
}

test_attached_default_opens_next() {
  config 'HOST=fakehost'
  sessions 'claude 1'
  run
  expect_session claude-2
}

test_reuses_detached_numbered_session() {
  config 'HOST=fakehost'
  sessions 'claude 1' 'claude-2 1' 'claude-3 0'
  run
  expect_session claude-3
}

test_skips_attached_numbered_sessions() {
  config 'HOST=fakehost'
  sessions 'claude 2' 'claude-2 1' 'claude-3 1' 'other 0'
  run
  expect_session claude-4
}

test_prefix_match_is_exact() {
  config 'HOST=fakehost'
  sessions 'claude-old 1' 'claude2 1'
  run
  expect_session claude
}

test_new_never_reuses() {
  config 'HOST=fakehost'
  sessions 'claude 0' 'claude-2 0'
  run --new
  expect_session claude-3
}

test_named_session() {
  config 'HOST=fakehost'
  run --session notes
  expect_session notes
  run --session=notes2
  expect_session notes2
}

test_named_session_rejects_odd_names() {
  config 'HOST=fakehost'
  run --session 'a;b'
  expect_rc 1
  expect_out "session name may only hold"
}

test_attach_takes_over_default() {
  config 'HOST=fakehost'
  sessions 'claude 1'
  run --attach
  expect_session claude
  grep -q -- "new-session -A -D" "$FAKE_DIR/tmux.log" || fail "attach does not detach other clients"
}

test_arguments_reach_claude_unchanged() {
  config 'HOST=fakehost'
  # shellcheck disable=SC2016
  run -- --resume "it's \"quoted\"" 'two  spaces' '$HOME `id`' ';exit 1' '--'
  expect_rc 0
  expect_file_line "$FAKE_DIR/claude.log" "arg=--resume"
  expect_file_line "$FAKE_DIR/claude.log" "arg=it's \"quoted\""
  expect_file_line "$FAKE_DIR/claude.log" "arg=two  spaces"
  # shellcheck disable=SC2016
  expect_file_line "$FAKE_DIR/claude.log" 'arg=$HOME `id`'
  expect_file_line "$FAKE_DIR/claude.log" "arg=;exit 1"
  expect_file_line "$FAKE_DIR/claude.log" "arg=--"
}

test_first_unknown_argument_starts_claude_args() {
  config 'HOST=fakehost'
  run -c --new
  expect_session claude
  expect_file_line "$FAKE_DIR/claude.log" "arg=-c"
  expect_file_line "$FAKE_DIR/claude.log" "arg=--new"
}

test_remote_command() {
  config 'HOST=fakehost' 'REMOTE_COMMAND=claude --model opus'
  run
  expect_file_line "$FAKE_DIR/claude.log" "arg=--model"
  expect_file_line "$FAKE_DIR/claude.log" "arg=opus"
}

test_agent_link() {
  config 'HOST=fakehost'
  SSH_AUTH_SOCK=$WORK/agent.sock run
  expect_rc 0
  [ "$(readlink "$HOME/.ssh/ssh-claude-agent.sock")" = "$WORK/agent.sock" ] || fail "agent link not made"
  expect_file_line "$FAKE_DIR/claude.log" "sock=$HOME/.ssh/ssh-claude-agent.sock"
}

test_no_agent_no_link() {
  config 'HOST=fakehost'
  run
  [ ! -e "$HOME/.ssh/ssh-claude-agent.sock" ] || fail "link made without an agent"
  expect_file_line "$FAKE_DIR/claude.log" "sock="
}

test_agent_link_per_session() {
  config 'HOST=fakehost'
  touch "$WORK/first.sock"
  SSH_AUTH_SOCK=$WORK/first.sock run
  SSH_AUTH_SOCK=$WORK/second.sock run --session other
  expect_rc 0
  [ "$(readlink "$HOME/.ssh/ssh-claude-agent.other.sock")" = "$WORK/second.sock" ] || fail "no link of its own for session other"
  [ "$(readlink "$HOME/.ssh/ssh-claude-agent.sock")" = "$WORK/first.sock" ] || fail "session other moved the default session's link"
  expect_file_line "$FAKE_DIR/claude.log" "sock=$HOME/.ssh/ssh-claude-agent.other.sock"
}

test_dead_agent_links_are_repointed() {
  config 'HOST=fakehost'
  SSH_AUTH_SOCK=$WORK/gone.sock run
  SSH_AUTH_SOCK=$WORK/also-gone.sock run --session other
  touch "$WORK/new.sock"
  SSH_AUTH_SOCK=$WORK/new.sock run --session third
  expect_rc 0
  [ "$(readlink "$HOME/.ssh/ssh-claude-agent.sock")" = "$WORK/new.sock" ] || fail "dead default link not repointed"
  [ "$(readlink "$HOME/.ssh/ssh-claude-agent.other.sock")" = "$WORK/new.sock" ] || fail "dead session link not repointed"
}

test_only_the_session_connection_forwards_the_agent() {
  config 'HOST=fakehost' 'FORWARD_AGENT=yes' 'SSH_OPTIONS=-A'
  sessions 'claude 1'
  run
  expect_rc 0
  run bus send someone hello
  grep -q -- " -A -o ServerAlive.* -t fakehost" "$FAKE_DIR/ssh.log" || fail "the session connection lost -A: $(cat "$FAKE_DIR/ssh.log")"
  ! grep '^ssh ' "$FAKE_DIR/ssh.log" | grep -v -- " -t fakehost" | grep -qv -- " -a " || fail "a helper connection forwards the agent: $(cat "$FAKE_DIR/ssh.log")"
  [ "$(grep -c -- "^ssh .* -a " "$FAKE_DIR/ssh.log")" -ge 2 ] || fail "expected the session pick and the bus send with -a: $(cat "$FAKE_DIR/ssh.log")"
}

test_agent_link_off() {
  config 'HOST=fakehost' 'AGENT_LINK='
  SSH_AUTH_SOCK=$WORK/agent.sock run
  [ ! -e "$HOME/.ssh/ssh-claude-agent.sock" ] || fail "link made with AGENT_LINK empty"
}

test_forward_agent_and_ssh_options() {
  config 'HOST=fakehost' 'FORWARD_AGENT=yes' 'SSH_OPTIONS=-p 2222 -o Compression=yes'
  run
  grep -q -- "-p 2222 -o Compression=yes -A .*-t fakehost" "$FAKE_DIR/ssh.log" || fail "ssh options: $(cat "$FAKE_DIR/ssh.log")"
}

test_session_gets_the_wayland_display() {
  config 'HOST=fakehost'
  touch "$XDG_RUNTIME_DIR/wayland-1.lock" "$XDG_RUNTIME_DIR/wayland-1"
  run
  expect_file_line "$FAKE_DIR/claude.log" "wayland=wayland-1"
}

test_session_display_override() {
  config 'HOST=fakehost' 'CLIPBOARD=wayland' 'CLIPBOARD_DISPLAY=wayland-7'
  run
  expect_file_line "$FAKE_DIR/claude.log" "wayland=wayland-7"
}

test_session_without_a_display() {
  config 'HOST=fakehost'
  run
  expect_file_line "$FAKE_DIR/claude.log" "wayland=unset"
}

test_session_display_off() {
  config 'HOST=fakehost' 'CLIPBOARD=none'
  touch "$XDG_RUNTIME_DIR/wayland-1"
  run
  expect_file_line "$FAKE_DIR/claude.log" "wayland=unset"
  expect_file_line "$FAKE_DIR/claude.log" "display=unset"
}

test_unreachable_host() {
  config 'HOST=unreachable'
  run
  expect_rc 1
  expect_out "could not reach unreachable"
}

test_list() {
  config 'HOST=fakehost'
  sessions 'claude: 1 windows'
  run --list
  expect_rc 0
  expect_out "claude: 1 windows"
  rm "$FAKE_DIR/sessions"
  run --list
  expect_out "no sessions"
}

test_bus_over_ssh() {
  config 'HOST=fakehost' 'BUS_NAME=laptop'
  run bus peek desk
  expect_out 0
  run bus send desk "it's a \"test\" with \$HOME"
  expect_rc 0
  expect_out sent
  printf 'second\nline\n' | "$BASH_UNDER_TEST" "$CLI" bus send desk >/dev/null
  run bus peek desk
  expect_out 2
  run bus inbox desk
  expect_rc 0
  expect_out "from: laptop"
  expect_out "it's a \"test\" with \$HOME"
  expect_out "second
line"
  run bus peek desk
  expect_out 0
  [ "$(find "$HOME/.ssh-claude/bus/desk/read" -name "*.msg" | wc -l | tr -d ' ')" = 2 ] || fail "messages not moved to read/"
  [ "$(find "$HOME/.ssh-claude/bus/desk" -name '*.msg' -perm -044 | wc -l | tr -d ' ')" = 0 ] || fail "message readable by others"
}

test_bus_local_inside_session() {
  config 'HOST=unreachable'
  SSH_CLAUDE_SESSION=claude run bus send laptop hello
  expect_rc 0
  SSH_CLAUDE_SESSION=claude run bus inbox laptop
  expect_out hello
}

test_bus_local_without_host() {
  run bus send laptop hello
  expect_rc 0
  run bus inbox laptop
  expect_out hello
}

test_bus_off() {
  config 'HOST=fakehost' 'BUS=off'
  run bus send desk hi
  expect_rc 1
  expect_out "the bus is off"
}

test_bus_rejects_bad_names() {
  config 'HOST=fakehost'
  run bus send '../x' hi
  expect_rc 1
  expect_out "mailbox name may only hold"
  run bus send 'a$(id)' hi
  expect_rc 1
}

# Runs "bus watch" as a hook would, for the Claude session $1, and waits up to 5 seconds for it.
watch() {
  local sid=$1 i=0
  shift
  printf '{"session_id": "%s", "hook_event_name": "Stop"}' "$sid" |
    "$BASH_UNDER_TEST" "$CLI" bus watch "$@" >"$WORK/watch.out" 2>"$WORK/watch.err" &
  WATCH_PID=$!
  while kill -0 "$WATCH_PID" 2>/dev/null && [ $i -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  if kill -0 "$WATCH_PID" 2>/dev/null; then
    RC=running
  else
    wait "$WATCH_PID"
    RC=$?
  fi
  OUT=$(cat "$WORK/watch.err")
}

stop_watch() {
  kill "$WATCH_PID" 2>/dev/null
  wait "$WATCH_PID" 2>/dev/null
}

test_bus_session_addresses() {
  config 'HOST=fakehost' 'BUS_NAME=desk'
  SSH_CLAUDE_SESSION=claude-2 run bus send laptop "from a session"
  run bus inbox laptop
  expect_out "from: desk/claude-2"
  run bus send desk/claude-2 "to a session"
  [ -n "$(find "$HOME/.ssh-claude/bus/desk/sessions/claude-2" -name '*.msg')" ] || fail "not in the session's mailbox"
  run bus peek desk
  expect_out 0
  run bus inbox desk/claude-2
  expect_out "to a session"
}

test_bus_rejects_bad_session_addresses() {
  config 'HOST=fakehost'
  run bus send 'desk/a.b' hi
  expect_rc 1
  run bus send 'desk/' hi
  expect_rc 1
  run bus send '../desk' hi
  expect_rc 1
}

test_watch_delivers_to_its_session() {
  config 'BUS_NAME=desk'
  sessions 'claude 1' 'claude-2 1'
  run bus send desk/claude-2 "for claude-2"
  SSH_CLAUDE_SESSION=claude-2 watch sid-1
  expect_rc 2
  expect_out "New message on the ssh-claude bus"
  expect_out "for claude-2"
}

test_watch_leaves_the_machine_mailbox_to_the_default_session() {
  config 'BUS_NAME=desk'
  sessions 'claude 1' 'claude-2 1'
  run bus send desk "for the machine"
  SSH_CLAUDE_SESSION=claude-2 watch sid-2
  expect_rc running
  stop_watch
  run bus peek desk
  expect_out 1
  SSH_CLAUDE_SESSION=claude watch sid-1
  expect_rc 2
  expect_out "for the machine"
}

test_watch_takes_the_machine_mailbox_without_a_default_session() {
  config 'BUS_NAME=desk'
  sessions 'claude-2 1'
  run bus send desk "for the machine"
  SSH_CLAUDE_SESSION=claude-2 watch sid-2
  expect_rc 2
  expect_out "for the machine"
}

test_watch_over_ssh() {
  config 'HOST=fakehost' 'BUS_NAME=laptop'
  SSH_CLAUDE_SESSION=claude run bus send laptop "for the laptop"
  watch sid-1
  expect_rc 2
  expect_out "from: laptop/claude"
  expect_out "for the laptop"
}

test_watch_waits_for_a_message() {
  config 'HOST=fakehost' 'BUS_NAME=laptop'
  printf '{"session_id": "sid-1"}' | "$BASH_UNDER_TEST" "$CLI" bus watch 2>"$WORK/watch.err" &
  WATCH_PID=$!
  sleep 0.5
  kill -0 "$WATCH_PID" 2>/dev/null || fail "watch ended without a message"
  run bus send laptop "late message"
  wait "$WATCH_PID"
  RC=$?
  OUT=$(cat "$WORK/watch.err")
  expect_rc 2
  expect_out "late message"
}

# Two Claude sessions on a laptop, as the processes $A and $B.
two_claudes() {
  sleep 30 &
  A=$!
  sleep 30 &
  B=$!
}

end_claudes() {
  kill "$A" "$B" 2>/dev/null
  wait "$A" "$B" 2>/dev/null
}

test_client_session_signs_and_gets_its_replies() {
  config 'HOST=fakehost' 'BUS_NAME=laptop'
  two_claudes
  CLAUDE_PID=$A run bus send desk "from A"
  run bus inbox desk
  expect_out "from: laptop/p$A"
  SSH_CLAUDE_SESSION=claude run bus send "laptop/p$A" "reply to A"
  CLAUDE_PID=$B watch sid-b
  expect_rc running
  stop_watch
  CLAUDE_PID=$A watch sid-a
  expect_rc 2
  expect_out "reply to A"
  end_claudes
}

test_client_machine_mail_goes_to_the_last_sender() {
  config 'HOST=fakehost' 'BUS_NAME=laptop'
  two_claudes
  CLAUDE_PID=$A run bus send desk "from A"
  SSH_CLAUDE_SESSION=claude run bus send laptop "for the laptop"
  CLAUDE_PID=$B watch sid-b
  expect_rc running
  stop_watch
  CLAUDE_PID=$A watch sid-a
  expect_rc 2
  expect_out "for the laptop"
  end_claudes
}

test_client_machine_mail_after_the_last_sender_ended() {
  config 'HOST=fakehost' 'BUS_NAME=laptop'
  two_claudes
  CLAUDE_PID=$A run bus send desk "from A"
  SSH_CLAUDE_SESSION=claude run bus send laptop "for the laptop"
  SSH_CLAUDE_SESSION=claude run bus send "laptop/p$A" "left for A"
  kill "$A"
  wait "$A" 2>/dev/null
  CLAUDE_PID=$B watch sid-b
  expect_rc 2
  expect_out "for the laptop"
  expect_out "left for A"
  end_claudes
}

test_one_watcher_per_claude_session() {
  config 'HOST=fakehost' 'BUS_NAME=laptop'
  watch sid-1
  expect_rc running
  local first=$WATCH_PID
  watch sid-1
  expect_rc 0
  watch sid-2
  expect_rc running
  stop_watch
  WATCH_PID=$first
  stop_watch
  [ -z "$(find "$TMPDIR" -path '*ssh-claude-watch*' -mindepth 2)" ] || fail "locks left behind"
}

logins() {
  grep -c -- ' -N ' "$FAKE_DIR/ssh.log" 2>/dev/null
}

expect_logins() {
  [ "$(logins)" = "$1" ] || fail "$(logins) logins, expected $1: $(cat "$FAKE_DIR/ssh.log")"
}

test_helpers_share_one_login() {
  config 'HOST=fakehost' 'BUS_NAME=laptop'
  FAKE_NO_MASTER=1 run --list
  FAKE_NO_MASTER=1 run bus send desk hello
  FAKE_NO_MASTER=1 run bus peek desk
  expect_rc 0
  expect_out 1
  expect_logins 1
  ! grep '^ssh ' "$FAKE_DIR/ssh.log" | grep -v -e ' -N ' -e ' -O ' | grep -qv -- 'ProxyCommand=false' ||
    fail "a command could log in by itself: $(cat "$FAKE_DIR/ssh.log")"
}

test_failed_background_login_pauses_every_process() {
  config 'HOST=unreachable' 'BUS_NAME=laptop'
  watch sid-1
  expect_rc running
  stop_watch
  watch sid-2
  stop_watch
  run bus send desk hello
  expect_rc 1
  expect_out "could not reach unreachable"
  expect_out "pause for"
  expect_logins 1
}

test_hung_background_login_is_given_up() {
  config 'HOST=fakehost' 'LOGIN_TIMEOUT=1'
  FAKE_NO_MASTER=1 FAKE_LOGIN=hang run bus peek desk
  expect_rc 1
  expect_out "longer than LOGIN_TIMEOUT=1"
  FAKE_NO_MASTER=1 run bus peek desk
  expect_rc 1
  expect_logins 1
}

test_one_login_at_a_time() {
  config 'HOST=fakehost' 'LOGIN_TIMEOUT=2'
  FAKE_NO_MASTER=1 FAKE_LOGIN=hang "$BASH_UNDER_TEST" "$CLI" bus peek desk >/dev/null 2>&1 &
  local first=$!
  sleep 0.5
  FAKE_NO_MASTER=1 FAKE_LOGIN=hang run bus peek desk
  expect_rc 1
  expect_logins 1
  wait "$first"
}

test_login_at_the_terminal_ends_the_pause() {
  config 'HOST=fakehost' 'LOGIN_TIMEOUT=1'
  FAKE_NO_MASTER=1 FAKE_LOGIN=hang run bus peek desk
  expect_rc 1
  FAKE_NO_MASTER=1 run --list
  expect_rc 0
  expect_logins 2
  FAKE_NO_MASTER=1 run bus peek desk
  expect_rc 0
  [ -z "$(find "$HOME/.local/state/ssh-claude" -name '*.pause')" ] || fail "pause left behind"
}

# Runs ssh-claude as the terminal tab $1.
tab() {
  local key=$1
  shift
  SSH_CLAUDE_TAB_KEY=$key run "$@"
}

tab_token() {
  cut -d' ' -f1 "$HOME/.local/state/ssh-claude/tabs/$1"
}

claude_arg_after() {
  sed -n "/^arg=$1\$/{n;s/^arg=//p;}" "$FAKE_DIR/claude.log"
}

test_tab_starts_its_own_conversation() {
  config 'HOST=fakehost'
  tab t1
  expect_rc 0
  expect_file_line "$FAKE_DIR/claude.log" "arg=--session-id"
  local id token
  id=$(claude_arg_after --session-id)
  token=$(tab_token t1)
  [[ $id =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || fail "not a UUID: $id"
  expect_file_line "$HOME/.ssh-claude/tabs/$token" "$id"
  expect_file_line "$FAKE_DIR/claude.log" "tab=$token"
}

test_tab_resumes_its_conversation_after_claude_quit() {
  config 'HOST=fakehost'
  tab t1
  local id
  id=$(claude_arg_after --session-id)
  tab t1
  expect_rc 0
  expect_session claude
  [ "$(claude_arg_after --resume)" = "$id" ] || fail "did not resume $id: $(cat "$FAKE_DIR/claude.log")"
}

test_tab_reattaches_its_own_session() {
  config 'HOST=fakehost'
  tab t1
  sessions 'claude 1'
  tab t2
  expect_session claude-2
  sessions 'claude 0' 'claude-2 0'
  : >"$FAKE_DIR/tmux.log"
  tab t2
  expect_session claude-2
  ! grep -q -- '--resume\|--session-id' "$FAKE_DIR/claude.log" || fail "a running session got new arguments"
}

test_tab_leaves_other_open_tabs_sessions() {
  config 'HOST=fakehost'
  tab t1
  sessions 'claude 0'
  tab t2
  expect_session claude-2
}

test_tab_follows_clear_and_resume() {
  config 'HOST=fakehost' 'BUS_NAME=desk'
  tab t1
  local token new=1111aaaa-0000-4000-8000-000000000001
  token=$(tab_token t1)
  printf '{"session_id": "%s", "hook_event_name": "SessionStart"}' "$new" |
    SSH_CLAUDE_SESSION=claude SSH_CLAUDE_TAB=$token "$BASH_UNDER_TEST" "$CLI" bus watch 2>/dev/null &
  WATCH_PID=$!
  sleep 0.5
  stop_watch
  tab t1
  [ "$(claude_arg_after --resume)" = "$new" ] || fail "did not resume $new: $(cat "$FAKE_DIR/claude.log")"
}

test_tab_resume_without_a_saved_conversation_starts_it() {
  config 'HOST=fakehost'
  tab t1
  local id
  id=$(claude_arg_after --session-id)
  FAKE_NO_CONVERSATION=1 tab t1
  expect_rc 0
  [ -f "$FAKE_DIR/claude.resume" ] || fail "no resume was tried"
  [ "$(claude_arg_after --session-id)" = "$id" ] || fail "did not start $id: $(cat "$FAKE_DIR/claude.log")"
}

test_tab_with_claude_arguments_adds_none() {
  config 'HOST=fakehost'
  tab t1 -- -c
  ! grep -q -- 'arg=--session-id' "$FAKE_DIR/claude.log" || fail "added --session-id to the user's arguments"
  expect_file_line "$FAKE_DIR/claude.log" "arg=-c"
}

test_tab_resume_off() {
  config 'HOST=fakehost' 'TAB_RESUME=off'
  tab t1
  ! grep -q -- 'arg=--session-id' "$FAKE_DIR/claude.log" || fail "TAB_RESUME=off still sets an id"
  [ ! -e "$HOME/.local/state/ssh-claude/tabs/t1" ] || fail "TAB_RESUME=off still records the tab"
}

test_hooks_install_and_uninstall() {
  command -v jq >/dev/null 2>&1 || return 0
  export SSH_CLAUDE_SETTINGS=$WORK/settings.json
  printf '{"model": "opus", "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "mine"}]}]}}' >"$SSH_CLAUDE_SETTINGS"
  run hooks install
  expect_rc 0
  run hooks install
  [ "$(jq '.hooks.SessionStart | length' "$SSH_CLAUDE_SETTINGS")" = 1 ] || fail "SessionStart: $(cat "$SSH_CLAUDE_SETTINGS")"
  [ "$(jq '.hooks.Stop | length' "$SSH_CLAUDE_SETTINGS")" = 2 ] || fail "Stop: $(cat "$SSH_CLAUDE_SETTINGS")"
  [ "$(jq '.hooks.Stop[1].hooks[0].asyncRewake' "$SSH_CLAUDE_SETTINGS")" = true ] || fail "not asyncRewake"
  jq -r '.hooks.Stop[1].hooks[0].command' "$SSH_CLAUDE_SETTINGS" | grep -q "^'$CLI' bus watch$" || fail "command: $(jq -r '.hooks.Stop[1].hooks[0].command' "$SSH_CLAUDE_SETTINGS")"
  run hooks uninstall
  expect_rc 0
  [ "$(jq -c . "$SSH_CLAUDE_SETTINGS")" = '{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"mine"}]}]}}' ] || fail "uninstall left: $(cat "$SSH_CLAUDE_SETTINGS")"
  unset SSH_CLAUDE_SETTINGS
}

test_init() {
  run init fakehost
  expect_rc 0
  expect_out "Wrote"
  expect_out "ok    tmux"
  expect_file_line "$XDG_CONFIG_HOME/ssh-claude/config" "HOST=fakehost"
  run init otherhost
  expect_rc 1
  expect_out "exists"
  run init otherhost --force
  expect_rc 0
  expect_file_line "$XDG_CONFIG_HOME/ssh-claude/config" "HOST=otherhost"
}

test_init_reads_environment() {
  SSH_CLAUDE_SSH_OPTIONS='-p 2222' run init fakehost
  expect_rc 0
  grep -q -- "-p 2222" "$FAKE_DIR/ssh.log" || fail "init ignored SSH_CLAUDE_SSH_OPTIONS"
}

test_init_template_loads() {
  run init fakehost
  run --list
  expect_rc 0
}

test_init_needs_host_without_terminal() {
  run init </dev/null
  expect_rc 1
  expect_out "usage: ssh-claude init HOST"
}

for f in $(declare -F | sed -n 's/^declare -f \(test_.*\)/\1/p'); do t "$f"; done
printf '\n%s passed, %s failed (%s)\n' "$PASS" "$FAIL" "$("$BASH_UNDER_TEST" -c 'echo bash $BASH_VERSION')"
[ "$FAIL" -eq 0 ]
