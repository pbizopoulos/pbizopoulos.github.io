{ inputs, pkgs, ... }:
let
  termux = pkgs.replaceVars ../laptop/termux.sh {
    sshOpen = builtins.readFile ../laptop/ssh-open.sh;
  };
in
inputs.flake-conventions.lib.mkHtmlPackage {
  inherit pkgs;
  meta = {
    description = "Paschalis Bizopoulos's research experience, publications, and curriculum vitae";
    homepage = "https://pbizopoulos.github.io/";
  };
  passthru.termux = termux;
  postInstall = "cp ${termux} $out/termux.sh";
  src = ./.;
}
