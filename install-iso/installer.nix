{
  disko,
  nixos-install,
  pkgs,
}:
let
  usage = "install-nixos <hostname> <username> <old-home-partition>";
in
pkgs.writeShellApplication {
  name = "install-nixos";
  passthru.usage = usage;
  runtimeInputs = [
    disko
    pkgs.coreutils
    pkgs.git
    pkgs.mkpasswd
    pkgs.nix
    nixos-install
    pkgs.sudo
    pkgs.util-linux
  ];
  text = ''
    if [ "$#" -ne 3 ]; then
      echo "Usage: ${usage}" >&2
      exit 1
    fi
    if [ "$EUID" -ne 0 ]; then
      exec sudo "$0" "$@"
    fi
    hostname="$1"
    username="$2"
    for name in "$hostname" "$username"; do
      if [[ ! $name =~ ^[a-zA-Z0-9_][a-zA-Z0-9_-]*$ ]]; then
        echo "Invalid host or user name" >&2
        exit 1
      fi
    done
    installer_tmp="$(mktemp -d)"
    old_home="$(mktemp -d)"
    target="/mnt/home/$username"
    cleanup() {
      if mountpoint -q "$old_home"; then
        umount "$old_home" || return
      fi
      rmdir "$old_home"
      rm -rf "$installer_tmp"
    }
    trap cleanup EXIT
    mount -o ro,nosuid,nodev,noexec -- "$3" "$old_home"
    source_home="$old_home/$username"
    if [[ -L $source_home || -L $source_home/.git ]]; then
      echo "Refusing a symlinked home or Git directory" >&2
      exit 1
    fi
    if [[ -e $source_home/.git ]]; then
      # Only the previous owner should read the old repository's Git config.
      uid=$(stat -c %u "$source_home")
      if ((uid == 0)); then
        echo "Refusing to read the old Git home as root" >&2
        exit 1
      fi
      setpriv --reuid="$uid" --regid=nogroup --clear-groups --no-new-privs \
        env -i HOME=/var/empty PATH="$PATH" \
        git -C "$source_home" bundle create - --all > "$installer_tmp/home.bundle"
    fi
    umount "$old_home"
    git clone https://github.com/pbizopoulos/pbizopoulos.github.io "$installer_tmp/config"
    flake="$installer_tmp/config#$hostname"
    nix eval --raw "$installer_tmp/config#nixosConfigurations.$hostname.config" \
      --apply "config: assert config.users.users.\"$username\".isNormalUser; config.system.build.toplevel.drvPath" >/dev/null
    echo "Choose the password for $username:"
    mkpasswd -m sha-512 > "$installer_tmp/password"
    chmod 600 "$installer_tmp/password"
    echo "Partitioning the disks configured for $hostname."
    disko --flake "$flake" --mode disko
    install -D -m 600 "$installer_tmp/password" "/mnt/persistent/passwords/$username"
    nixos-install --flake "$flake" --no-root-passwd
    if [ -f "$installer_tmp/home.bundle" ]; then
      git clone "$installer_tmp/home.bundle" "$target"
      git -c safe.directory="$target" -C "$target" remote remove origin
      chown -R --reference="$target" "$target"
    fi
  '';
}
