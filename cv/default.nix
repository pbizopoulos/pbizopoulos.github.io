{ inputs, pkgs, ... }:
inputs.flake-conventions.lib.mkHtmlPackage {
  inherit pkgs;
  meta = {
    description = "Paschalis Bizopoulos's research experience, publications, and curriculum vitae";
    homepage = "https://pbizopoulos.github.io/";
  };
  src = ./.;
}
