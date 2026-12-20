{ configuration, pkgs }:
let
  image = configuration.extendModules {
    modules = [
      ({ modulesPath, ... }: {
        environment.systemPackages = [ pkgs.git ];
        imports = [ (modulesPath + "/testing/test-instrumentation.nix") ];
        isoImage = {
          squashfsCompression = "zstd -Xcompression-level 1";
          storeContents = [ installer ];
        };
        users.users.root.initialHashedPassword = pkgs.lib.mkForce null;
      })
    ];
  };
  installer = pkgs.callPackage ./installer.nix {
    disko = pkgs.writeShellScriptBin "disko" ''
      touch /partitioned
    '';
    nixos-install = pkgs.writeShellScriptBin "nixos-install" ''
      test -f /partitioned && install -d -o 1000 -g 100 /mnt/home/alice
    '';
  };
  iso = image.config.system.build.isoImage;
  qemu = import (pkgs.path + "/nixos/lib/qemu-common.nix") { inherit (pkgs) lib stdenv; };
in
pkgs.testers.runNixOSTest {
  globalTimeout = 300;
  name = "install-isoVm";
  nodes = { };
  requiredFeatures.kvm = true;
  testScript = ''
    machine = create_machine("${qemu.qemuBinary pkgs.qemu_test} -m 2048 -cdrom ${iso}/iso/${iso.isoName}")
    driver.machines_qemu.append(machine)
    machine.start()
    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("register-nix-paths.service")
    machine.succeed("nix-store --query --hash /run/current-system")
    machine.succeed("""
      set -eu
      git config --global user.name Alice
      git config --global user.email alice@example.org
      git init /config
      echo '{ outputs = { self }: { nixosConfigurations.laptop.config = {
        system.build.toplevel.drvPath = "test";
        users.users.alice.isNormalUser = true;
        users.users.linked.isNormalUser = true;
      }; }; }' > /config/flake.nix
      git -C /config add flake.nix
      git -C /config commit -m config
      git config --global url.file:///config.insteadOf https://github.com/pbizopoulos/pbizopoulos.github.io
      mkdir /old /scratch
      truncate -s 32M /old.img
      mkfs.ext4 /old.img
      mount /old.img /old
      git init /old/alice
      echo restored > /old/alice/document
      git -C /old/alice add document
      git -C /old/alice commit -m initial
      chown -R 1000:100 /old/alice
      chmod 700 /old/alice
      ln -s alice /old/linked
      umount /old
    """)
    install = "echo test | TMPDIR=/scratch setsid --wait ${pkgs.lib.getExe installer}"
    for args in ["unknown alice", "laptop bob", "laptop linked"]:
        with subtest(f"Stop before partitioning for {args}"):
            machine.fail(f"{install} {args} /old.img")
            machine.succeed('test ! -e /partitioned && test -z "$(ls -A /scratch)"')
    with subtest("Restore a Git home and keep the password private"):
        machine.succeed(f"{install} laptop alice /old.img")
        machine.succeed("""
          set -eu
          cd /mnt/home/alice
          grep -qx restored document
          git -c safe.directory=$PWD diff --exit-code HEAD -- document
          test "$(stat -c %u document)" = 1000
          test -z "$(git -c safe.directory=$PWD remote)"
          test "$(stat -c %a /mnt/persistent/passwords/alice)" = 600
          test -s /mnt/persistent/passwords/alice
          test -z "$(ls -A /scratch)"
        """)
    machine.shutdown()
  '';
}
