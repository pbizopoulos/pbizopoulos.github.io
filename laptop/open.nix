{ pkgs, ... }:
let
  client = import ../ssh-open { inherit pkgs; };
in
{
  programs.bash.interactiveShellInit = "source ${./ssh-open.sh}";
  users.users.pbizopoulos.packages = [
    client
    client.open
    pkgs.socat
    pkgs.xdg-utils
  ];
}
