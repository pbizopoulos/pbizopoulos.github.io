#!/bin/sh
set -eu

# Read the complete installer before changing anything when piped into sh.
{
  : "${TERMUX_VERSION:?Run this installer in Termux.}"

  host_file=$HOME/.ssh/open-host
  if [ -s "$host_file" ]; then
    host=$(cat "$host_file")
  else
    printf 'SSH destination (user@host or SSH alias): ' >/dev/tty
    IFS= read -r host </dev/tty
  fi
  case "$host" in
  '' | -* | *[!a-zA-Z0-9._@:%+-]*)
    echo 'Expected a single SSH destination.' >&2
    exit 1
    ;;
  esac

  pkg install -y bash openssh socat </dev/null
  umask 077
  tmp=$(mktemp "$HOME/.ssh-open.XXXXXXXX")
  trap 'rm -f "$tmp"' EXIT
  cat >"$tmp" <<'SSH_OPEN'
@sshOpen@
SSH_OPEN
  bash -ec 'source "$1"; declare -F ssh >/dev/null' bash "$tmp"
  mv -T "$tmp" "$HOME/ssh-open.sh"
  if [ ! -s "$host_file" ]; then
    mkdir -p "$HOME/.ssh"
    printf '%s\n' "$host" >"$host_file"
  fi

  hook='source ~/ssh-open.sh'
  if ! grep -Fxq "$hook" "$HOME/.bashrc" 2>/dev/null; then
    printf '\n%s\n' "$hook" >>"$HOME/.bashrc"
  fi
  printf 'Open a new Termux Bash session and run ssh %s\n' "$host"
}
