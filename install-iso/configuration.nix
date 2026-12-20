{
  inputs,
  modulesPath,
  pkgs,
  ...
}:
let
  inherit (inputs.disko.packages.${pkgs.stdenv.hostPlatform.system}) disko;
  installNixos = pkgs.callPackage ./installer.nix { inherit disko; };
in
{
  boot.zfs.forceImportRoot = false;
  environment.systemPackages = [
    installNixos
    disko
  ];
  imports = [
    (modulesPath + "/installer/cd-dvd/installation-cd-minimal.nix")
    ../common.nix
  ];
  users.motd = "Run '${installNixos.usage}'";
}
