{ pkgs, ... }:
let
  open = pkgs.writeShellApplication {
    name = "open";
    runtimeInputs = with pkgs; [
      imv
      mpv
      util-linux
      zathura
    ];
    text = ''
      if ((! $#)); then
        echo 'usage: open FILE ...' >&2
        exit 2
      fi
      for file; do
        [[ $file == /* ]] || file=$PWD/$file
        if [[ ! -f $file || ! -r $file ]]; then
          echo 'open: expected a readable file' >&2
          exit 1
        fi
        case ''${file,,} in
          *.pdf|*.djvu) viewer=(zathura) ;;
          *.jpg|*.jpeg|*.png|*.webp|*.gif|*.bmp|*.avif|*.heic|*.svg|*.tif|*.tiff) viewer=(imv) ;;
          *.mp4|*.mkv|*.webm|*.mov|*.avi|*.m4v|*.mp3|*.ogg|*.wav|*.flac|*.m4a|*.opus)
            viewer=(mpv --no-terminal --force-window=yes --no-ytdl --autoload-files=no) ;;
          *) echo 'open: unsupported file type' >&2; exit 1 ;;
        esac
        setsid -f "''${viewer[@]}" "$file" </dev/null >/dev/null 2>&1
      done
    '';
  };
in
pkgs.writeShellApplication {
  meta = {
    description = "Open remote files in local viewers during an SSH session";
    platforms = pkgs.lib.platforms.linux;
  };
  name = "ssh-open";
  passthru.open = open;
  runtimeInputs = [
    open
    pkgs.coreutils
    pkgs.iproute2
    pkgs.openssh
    pkgs.socat
    pkgs.xdg-utils
  ];
  text = ''
    exec ${pkgs.bash}/bin/bash ${../laptop/ssh-open.sh} "$@"
  '';
}
