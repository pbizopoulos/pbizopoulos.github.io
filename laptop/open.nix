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
  session = pkgs.writeShellApplication {
    name = "ssh-open";
    runtimeInputs = with pkgs; [
      open
      coreutils
      iproute2
      openssh
      socat
      sshfs
      util-linux
    ];
    text = builtins.readFile ./ssh-open.sh;
  };
in
{
  programs = {
    bash.interactiveShellInit = ''
      if [[ -r ~/.ssh/open-host ]]; then
        ssh() {
          if [[ $# == 1 && -t 0 && -t 1 && $1 == "$(<~/.ssh/open-host)" ]]; then
            ${session}/bin/ssh-open "$1"
          else
            command ssh "$@"
          fi
        }
      fi
    '';
    fuse.enable = true;
  };
  users.users.pbizopoulos.packages = [ open ];
}
