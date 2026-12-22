{
  inputs = {
    disko = {
      inputs.nixpkgs.follows = "flake-conventions/nixpkgs";
      url = "github:nix-community/disko";
    };
    flake-conventions.url = "github:afairesi/flake-conventions";
    preservation.url = "github:nix-community/preservation";
  };
  outputs =
    inputs:
    let
      inherit (flake.nixosConfigurations.laptop) pkgs;
      inherit (pkgs.stdenv.hostPlatform) system;
      flake = inputs.flake-conventions.lib.mkFlake {
        inherit inputs;
        artifacts = {
          packages = {
            cv.role = "server";
            ssh-open = {
              externalEffects = "Forwards a viewer socket and loopback ports for the selected SSH host.";
              role = "cli";
            };
          };
          repository = "github.com/pbizopoulos/pbizopoulos.github.io";
        };
        nixpkgs.config = {
          allowUnfree = true;
          permittedInsecurePackages = [ "broadcom-sta-6.30.223.271-63-6.18.68" ];
        };
      };
    in
    flake
    // {
      checks = flake.checks // {
        ${system} = flake.checks.${system} // {
          install-isoVm = import ./install-iso/test.nix {
            inherit pkgs;
            configuration = flake.nixosConfigurations.install-iso;
          };
          ssh-open = import ./laptop/test.nix {
            inherit pkgs;
            inherit (flake.packages.${system}) cv;
          };
        };
      };
      lib.nixosDeployments.main.laptop.localDevice =
        flake.nixosConfigurations.laptop.config.disko.devices.disk.main.device;
    };
}
