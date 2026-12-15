#!/bin/sh
# Installs ssh-claude into ~/.local/bin, or PREFIX/bin. Run it from a clone of the repository.
set -eu

prefix=${PREFIX:-$HOME/.local}
case ${1:-} in
  --uninstall)
    rm -f "$prefix/bin/ssh-claude"
    echo "Removed $prefix/bin/ssh-claude. Your config in ${XDG_CONFIG_HOME:-$HOME/.config}/ssh-claude is kept."
    exit 0
    ;;
  '') ;;
  *)
    echo "usage: [PREFIX=DIR] ./install.sh [--uninstall]" >&2
    exit 1
    ;;
esac

src=$(cd "$(dirname "$0")" && pwd)/bin/ssh-claude
mkdir -p "$prefix/bin"
cp "$src" "$prefix/bin/ssh-claude"
chmod 755 "$prefix/bin/ssh-claude"
echo "Installed $prefix/bin/ssh-claude"

case :$PATH: in
  *:"$prefix/bin":*) ;;
  *) echo "Add $prefix/bin to your PATH, for example in ~/.zshrc or ~/.bashrc: export PATH=\"$prefix/bin:\$PATH\"" ;;
esac
command -v ssh-claude >/dev/null 2>&1 && [ -f "${XDG_CONFIG_HOME:-$HOME/.config}/ssh-claude/config" ] ||
  echo "Next: ssh-claude init HOST"
