{ pkgs, ... }:
let
  termux = pkgs.replaceVars ../laptop/termux.sh {
    sshOpen = builtins.readFile ../laptop/ssh-open.sh;
  };
in
{
  meta = {
    description = "Paschalis Bizopoulos's research experience, publications, and curriculum vitae";
    homepage = "https://pbizopoulos.github.io/";
  };
  passthru.termux = termux;
  postInstall = "cp ${termux} $out/termux.sh";
}
