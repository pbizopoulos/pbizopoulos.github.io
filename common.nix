{
  imports = [ ./laptop/hardware-configuration.nix ];
  nix.settings.experimental-features = [
    "flakes"
    "nix-command"
  ];
  system.stateVersion = "25.11";
  time.timeZone = "Europe/Athens";
}
