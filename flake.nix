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
    inputs.flake-conventions.lib.mkFlake {
      inherit inputs;
      artifacts = {
        otherPackages = [ "cv" ];
        repository = "github.com/pbizopoulos/pbizopoulos.github.io";
      };
      nixpkgs.config = {
        allowUnfree = true;
        permittedInsecurePackages = [ "broadcom-sta-6.30.223.271-63-6.18.67" ];
      };
    };
}
