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
    case "$username" in
      ""|*[!a-zA-Z0-9_-]*)
        echo "Invalid username" >&2
        exit 1
        ;;
    esac
    installer_tmp="$(mktemp -d)"
    old_home="$installer_tmp/old-home"
    target="/mnt/home/$username"
    cleanup() {
      if mountpoint -q "$old_home"; then
        umount "$old_home" || return
      fi
      rm -rf "$installer_tmp"
    }
    trap cleanup EXIT
    mkdir "$old_home"
    mount -o ro "$3" "$old_home"
    if git -c safe.directory="*" -C "$old_home/$username" rev-parse --git-dir >/dev/null 2>&1; then
      git -c safe.directory="*" clone --bare --no-hardlinks "$old_home/$username" "$installer_tmp/home.git"
    fi
    umount "$old_home"
    git clone https://github.com/pbizopoulos/pbizopoulos.github.io "$installer_tmp/config"
    flake="$installer_tmp/config#$hostname"
    nix eval --raw "$installer_tmp/config#nixosConfigurations.$hostname.config.system.build.toplevel.drvPath" >/dev/null
    echo "Choose the password for $username:"
    mkpasswd -m sha-512 > "$installer_tmp/password"
    chmod 600 "$installer_tmp/password"
    echo "Partitioning the disks configured for $hostname."
    disko --flake "$flake" --mode disko
    install -D -m 600 "$installer_tmp/password" "/mnt/persistent/passwords/$username"
    nixos-install --flake "$flake" --no-root-passwd
    if [ -d "$installer_tmp/home.git" ]; then
      git clone "$installer_tmp/home.git" "$target"
      git -c safe.directory="$target" -C "$target" remote remove origin
      chown -R --reference="$target" "$target"
    fi
  '';
}
