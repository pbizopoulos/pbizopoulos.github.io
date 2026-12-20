# socat starts one child per file. Only accept absolute remote paths.
if [[ $1 == --request ]]; then
  IFS= read -r -t 10 -n 4097 -d "" file || exit 1
  if [[ $file != /* || /$file/ == */../* || ${#file} -gt 4096 ]]; then
    echo "open: invalid path"
    exit 1
  fi

  # Mount on first use. Multiple viewers can reuse this session's SFTP connection.
  (
    flock 9
    if ! mountpoint -q "$session/files"; then
      sshfs "$destination:/" "$session/files" -o ro,nosuid,nodev,noexec,follow_symlinks \
        -o "ControlPath=$session/master,BatchMode=yes" 9>&- || {
          echo "open: could not mount the remote files"
          exit 1
        }
    fi
  ) 9<"$session"
  open "$session/files$file" 2>&1
  echo ok
  exit
fi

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
    result=$(realpath -ze -- "$file" | nc -w 30 -U "$OPEN_SOCKET")
    if [[ $result != ok ]]; then
      printf '%s\n' "${result:-open: laptop unavailable}" >&2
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
      "${mux[@]}" -O cancel -L "localhost:$port:${active[$port]}" "$destination" &&
        unset 'active[$port]'
    done
    for port in "${!wanted[@]}"; do
      [[ -z ${active[$port]-} ]] || continue
      # OpenSSH can otherwise bind just one family when the other is busy.
      busy=$(ss -Hltn "sport = :$port") || continue
      [[ -z $busy ]] || continue
      if "${mux[@]}" -O forward -L "localhost:$port:${wanted[$port]}" "$destination"; then
        active[$port]=${wanted[$port]}
      fi
    done
  done
}

umask 077
destination=$1
session=$(mktemp -d "$XDG_RUNTIME_DIR/ssh-open.XXXXXXXXXX")
export destination session
socket="$HOME/.ssh/${session##*/}"
# Never start another connection if this session's master goes away.
mux=(ssh -F none -S "$session/master" -o ProxyCommand=false)

cleanup() {
  if [[ -n ${listener-} ]]; then kill "$listener" 2>/dev/null || true; fi
  if mountpoint -q "$session/files"; then
    fusermount3 -uz "$session/files"
  fi
  if [[ -S $session/master ]]; then
    "${mux[@]}" -O exit "$destination" 2>/dev/null || true
  fi
  rm -f "$session/requests"
  rmdir "$session/files" "$session"
}
trap cleanup EXIT
mkdir "$session/files"
socat -d0 "UNIX-LISTEN:$session/requests,fork" "EXEC:$0 --request" &
listener=$!

ssh -fNM -S "$session/master" -o ControlPersist=15s -o ExitOnForwardFailure=yes \
  -R "$socket:$session/requests" "$destination"
"${mux[@]}" -nT "$destination" "$(declare -f list_ports); list_ports" | forward_ports &
"${mux[@]}" -t "$destination" "
    export OPEN_SOCKET='$socket'
    trap 'unlink -- \"\$OPEN_SOCKET\"' EXIT
    $(declare -f open)
    export -f open
    bash -il
  "
