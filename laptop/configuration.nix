{
  inputs,
  lib,
  pkgs,
  ...
}:
let
  earlyMounts = {
    "/home".neededForBoot = true;
    "/persistent".neededForBoot = true;
  };
  ext4 = mountpoint: size: {
    inherit size;
    content = {
      inherit mountpoint;
      format = "ext4";
      type = "filesystem";
    };
  };
in
{
  boot.loader.systemd-boot.enable = true;
  disko.devices = {
    disk.main = {
      content = {
        partitions = {
          esp = {
            content = {
              format = "vfat";
              mountOptions = [ "umask=0077" ];
              mountpoint = "/boot";
              type = "filesystem";
            };
            end = "512M";
            type = "EF00";
          };
          home = ext4 "/home" "32G";
          nix = ext4 "/nix" "100%";
          persistent = ext4 "/persistent" "4M";
          swap = {
            content.type = "swap";
            size = "16G";
          };
        };
        type = "gpt";
      };
      device = "/dev/disk/by-id/ata-LITEON_L8H-256V2G-11_M.2_2280_256GB_TW0MGNHV5508559M0521";
    };
    nodev."/" = {
      fsType = "tmpfs";
      mountOptions = [ "mode=755" ];
    };
  };
  fileSystems = earlyMounts;
  fonts.packages = [
    pkgs.noto-fonts
    pkgs.noto-fonts-color-emoji
  ];
  hardware.graphics.enable = true;
  imports = [
    ../common.nix
    ./open.nix
    inputs.disko.nixosModules.disko
    inputs.preservation.nixosModules.default
  ];
  networking.wireless.iwd.enable = true;
  nix.settings.trusted-users = [ "pbizopoulos" ];
  preservation = {
    enable = true;
    preserveAt."/persistent" = {
      directories = [
        "/var/lib/iwd"
        {
          directory = "/var/lib/nixos";
          inInitrd = true;
        }
      ];
      files = [
        {
          file = "/etc/machine-id";
          inInitrd = true;
        }
      ];
    };
  };
  programs = {
    bash.promptInit = "";
    dwl = {
      enable = true;
      package = pkgs.dwl.override {
        configH = ./dwl-config.h;
      };
    };
    foot = {
      enable = true;
      settings.main.font = "Noto Sans Mono:size=11.25";
      theme = "solarized-light";
    };
    git = {
      config = {
        init.defaultBranch = "main";
        user = {
          email = "pbizop@gmail.com";
          name = "Paschalis Bizopoulos";
        };
      };
      enable = true;
    };
    google-chrome.enable = true;
    vim = {
      defaultEditor = true;
      enable = true;
      package = pkgs.vim.customize {
        vimrcConfig.customRC = "filetype plugin indent on";
      };
    };
  };
  security.pam.services.waylock = { };
  services.pipewire = {
    enable = true;
    pulse.enable = true;
    wireplumber.extraConfig."60-defaults"."wireplumber.settings" = {
      "device.routes.default-sink-volume" = 0.422;
      "device.routes.default-source-volume" = 1.0e-3;
    };
  };
  systemd.suppressedSystemUnits = [ "systemd-machine-id-commit.service" ];
  users = {
    mutableUsers = false;
    users.pbizopoulos = {
      extraGroups = [ "wheel" ];
      hashedPasswordFile = "/persistent/passwords/pbizopoulos";
      isNormalUser = true;
      packages = [ pkgs.waylock ];
    };
  };
  virtualisation.vmVariantWithDisko = {
    disko.devices.disk.main.content.partitions = {
      home.size = lib.mkForce "500M";
      swap.size = lib.mkForce "1M";
    };
    virtualisation.fileSystems = earlyMounts;
  };
}
