# Termux: curl -fsSL https://pbizopoulos.github.io/termux.sh | sh
if [[ ${BASH_SOURCE[0]} != "$0" ]]; then
  ssh() {
    if [[ $# == 1 && -t 0 && -t 1 && -r ~/.ssh/open-host && $1 == "$(<~/.ssh/open-host)" ]]; then
      bash "${BASH_SOURCE[0]}" "$1"
    else
      command ssh "$@"
    fi
  }
  return
fi

set -euo pipefail
if [[ $# != 1 || -z $1 || $1 == -* ]]; then
  echo 'usage: ssh-open HOST' >&2
  exit 2
fi

# Never start another connection if this session's master goes away.
mux() {
  ssh -F none -S "$session/master" -o ProxyCommand=false "$@"
}

# socat starts one child per file. Only accept absolute remote paths.
handle_request() {
  local file dir name viewer=open
  IFS= read -r -t 10 -n 4097 -d "" file || exit 1
  if [[ $file != /* || /$file/ == */../* || ${#file} -gt 4096 ]]; then
    echo "open: invalid path"
    exit 1
  fi

  # Viewers read asynchronously. Keep a separate copy per request until logout.
  dir=$(mktemp -d "$session/XXXXXXXXXX")
  name=${file##*/}
  if [[ -n ${TERMUX_VERSION-} ]]; then
    # termux-open passes the path to Android as a URI.
    name=${name//[?:#%]/_}
    viewer=termux-open
  fi
  if ! mux -nT "$destination" "cat -- ${file@Q}" >"$dir/$name"; then
    echo "open: could not download the remote file"
  elif command "$viewer" "$dir/$name" 2>&1; then
    echo ok
    return
  else
    echo "open: could not launch the viewer"
  fi
  rm -r -- "$dir"
  return 1
}

# Send this function to the login shell without installing files on the desktop.
open() {
  local file result
  if ((! $#)); then
    echo 'usage: open FILE ...' >&2
    return 2
  fi
  for file; do
    if [[ ! -f $file || ! -r $file ]]; then
      printf 'open: not a readable file: %q\n' "$file" >&2
      return 1
    fi
    result=$(realpath -ze -- "$file" | nc -w 3600 -U "$OPEN_SOCKET")
    if [[ $result != ok ]]; then
      printf '%s\n' "${result:-open: client unavailable}" >&2
      return 1
    fi
  done
}

# Run on the desktop. Each line is a complete snapshot, including empty ones.
list_ports() {
  while :; do
    ss -Hltne 'src 127.0.0.0/8 or src [::1]' |
      awk -v owner="uid:$UID" '$6 == owner { printf "%s ", $4 } END { print "" }' || break
    sleep 2
  done
}

# Keep a single loopback forward per port, preferring 127.0.0.1 on dual-stack servers.
forward_ports() {
  local -A active=() wanted=()
  local endpoints endpoint address port busy
  local bind=localhost
  # Android restricts ss. Bind one address so SSH can detect conflicts itself.
  if [[ -n ${TERMUX_VERSION-} ]]; then bind=127.0.0.1; fi
  local octet='(0|[1-9][0-9]?|1[0-9]{2}|2[0-4][0-9]|25[0-5])'
  while read -ra endpoints; do
    wanted=()
    for endpoint in "${endpoints[@]}"; do
      address=${endpoint%:*}
      port=${endpoint##*:}
      [[ $address == '[::1]' || $address =~ ^127(\.$octet){3}$ ]] || continue
      [[ $port =~ ^[1-9][0-9]{0,4}$ && $port -le 65535 ]] || continue
      if [[ -z ${wanted[$port]-} || $address == 127.0.0.1 ]]; then
        wanted[$port]=$endpoint
      fi
    done
    for port in "${!active[@]}"; do
      [[ ${active[$port]} != "${wanted[$port]-}" ]] || continue
      mux -O cancel -L "$bind:$port:${active[$port]}" "$destination" &&
        unset 'active[$port]'
    done
    for port in "${!wanted[@]}"; do
      [[ -z ${active[$port]-} ]] || continue
      # OpenSSH can otherwise bind just one family when the other is busy.
      if [[ $bind == localhost ]]; then
        busy=$(ss -Hltn "sport = :$port") || continue
        [[ -z $busy ]] || continue
      fi
      if mux -q -O forward -L "$bind:$port:${wanted[$port]}" "$destination"; then
        active[$port]=${wanted[$port]}
      fi
    done
  done
}

umask 077
destination=$1
session=$(mktemp -d "${XDG_RUNTIME_DIR:-$TMPDIR}/ssh-open.XXXXXXXXXX")
export destination session

cleanup() {
  if [[ -n ${listener-} ]]; then kill "$listener" 2>/dev/null || true; fi
  if [[ -S $session/master ]]; then
    mux -O exit "$destination" 2>/dev/null || true
  fi
  rm -rf -- "$session"
}
trap cleanup EXIT
(
  export -f mux handle_request
  exec socat -d0 "UNIX-LISTEN:$session/requests,fork" "EXEC:$BASH -euc handle_request"
) &
listener=$!

ssh -fNM -S "$session/master" -o ControlPersist=15s -o ExitOnForwardFailure=yes "$destination"
remote_home=$(mux -nT "$destination" 'printf %s ~')
# A remote path must not supply additional fields in the -R specification.
if [[ $remote_home != /* || $remote_home == *:* || $remote_home == *[[:cntrl:]]* ]]; then
  echo 'ssh-open: invalid remote home directory' >&2
  exit 1
fi
socket=$remote_home/.ssh/${session##*/}
mux -O forward -R "$socket:$session/requests" "$destination"
mux -nT "$destination" "$(declare -f list_ports); list_ports" | forward_ports &
mux -t "$destination" "
    export OPEN_SOCKET=${socket@Q}
    trap 'unlink -- \"\$OPEN_SOCKET\"' EXIT
    $(declare -f open)
    export -f open
    bash -il
  "
