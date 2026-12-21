{ cv, pkgs }:
let
  viewer =
    name:
    pkgs.writeShellScriptBin name ''
      printf '%s\n' "''${!#}" >> "$HOME/${name}.log"
    '';
in
pkgs.testers.runNixOSTest {
  globalTimeout = 180;
  name = "ssh-open";
  nodes = {
    client = {
      environment.systemPackages = [
        pkgs.tmux
        (pkgs.writeShellScriptBin "pkg" ''test "$*" = "install -y bash openssh socat"'')
        (viewer "termux-open")
        (viewer "termux-open-url")
      ];
      imports = [
        (import ./open.nix {
          pkgs = pkgs // {
            mpv = viewer "mpv";
            xdg-utils = viewer "xdg-open";
            zathura = viewer "zathura";
          };
        })
      ];
      users.users.pbizopoulos.isNormalUser = true;
    };
    desktop = {
      environment.systemPackages = [ pkgs.netcat-openbsd ];
      services.openssh.enable = true;
      systemd.services.cv.serviceConfig = {
        ExecStart = "${cv}/bin/cv --no-open -a 127.0.0.1 -p 8088";
        User = "researcher";
      };
      users.users.researcher.isNormalUser = true;
    };
  };
  testScript = ''
    from shlex import quote

    def local(cmd: str) -> str:
        return client.succeed("su - pbizopoulos -c " + quote(cmd))

    def remote(cmd: str) -> None:
        local("tmux send-keys " + quote(cmd) + " Enter")

    def install_termux() -> None:
        setup = "curl -fsSL http://127.0.0.1:8088/termux.sh | TERMUX_VERSION=test sh"
        prompt = "script -qec " + quote(setup) + " /dev/null"
        local("rm .ssh/open-host && printf '# keep' > .bashrc")
        local("! echo 'desktop;id' | " + prompt)
        local("test ! -e ssh-open.sh && test ! -e .ssh/open-host && test \"$(cat .bashrc)\" = '# keep'")
        local("echo researcher@desktop | " + prompt)
        local(setup)
        assert local("cat .ssh/open-host").strip() == "researcher@desktop"
        assert local("cat .bashrc").splitlines() == ["# keep", "source ~/ssh-open.sh"]

    start_all()
    client.wait_for_unit("multi-user.target")
    desktop.wait_for_unit("sshd.service")
    local("mkdir -p .ssh runtime && ssh-keygen -q -t ed25519 -N \"\" -f .ssh/id_ed25519")
    key = local("cat .ssh/id_ed25519.pub").strip()
    desktop.succeed("cd /home/researcher && mkdir -p .ssh && echo " + quote(key) + " > .ssh/authorized_keys && chown -R researcher .ssh")
    local("echo StrictHostKeyChecking accept-new > .ssh/config")
    with subtest("Run the packaged client without an open-host file"):
        local("tmux new -d 'env -u XDG_RUNTIME_DIR -u TMPDIR ssh-open researcher@desktop'")
        desktop.wait_until_succeeds("test -S /home/researcher/.ssh/ssh-open.*", timeout=15)
        remote("echo video > 'clip #1.MP4' && open 'clip #1.MP4'")
        client.wait_until_succeeds("test -s /home/pbizopoulos/mpv.log", timeout=15)
        video = local("cat mpv.log").strip()
        assert video.startswith("/tmp/ssh-open.") and video.endswith("/clip #1.MP4")
        assert local("cat " + quote(video)).strip() == "video"
        remote("exit")
        desktop.wait_until_succeeds("test ! -e /home/researcher/.ssh/ssh-open.*", timeout=15)
        client.wait_until_succeeds("test ! -e " + quote(video), timeout=15)

    local("echo researcher@desktop > .ssh/open-host")
    assert local("bash -ic 'ssh researcher@desktop hostname'").strip() == "desktop"

    for viewer, env, shell in [
        ("zathura", "XDG_RUNTIME_DIR=$HOME/runtime", 'bash -ic "ssh researcher@desktop"'),
        ("termux-open", "XDG_RUNTIME_DIR= TERMUX_VERSION=test TMPDIR=$HOME/runtime",
         'bash --norc -ic "source ~/.bashrc && ssh researcher@desktop"'),
    ]:
        with subtest(viewer):
            local(f"tmux new -d '{env} {shell}'")
            desktop.wait_until_succeeds("test -S /home/researcher/.ssh/ssh-open.*", timeout=15)
            remote("mkdir -p sub; echo one > 'file #1.PDF'; echo two > 'sub/file #1.PDF'")
            remote("open missing.pdf || open 'file #1.PDF' 'sub/file #1.PDF'")
            paths = f"/home/pbizopoulos/{viewer}.log"
            client.wait_until_succeeds(f"test $(wc -l < {paths}) = 2", timeout=15)
            copies = client.succeed(f"cat {paths}").splitlines()
            name = "file _1.PDF" if viewer == "termux-open" else "file #1.PDF"
            assert all(p.startswith("/home/pbizopoulos/runtime/") and p.endswith("/" + name) for p in copies)
            assert sorted(local("cat " + quote(p)).strip() for p in copies) == ["one", "two"]

            url = "https://example.org/docs?q=a%20b&lang=en#api"
            browser = "termux-open-url" if viewer == "termux-open" else "xdg-open"
            remote("open " + quote(url))
            client.wait_until_succeeds(f"test -s /home/pbizopoulos/{browser}.log", timeout=15)
            assert local(f"cat {browser}.log").splitlines() == [url]
            desktop.succeed("""
                for target in 'file:///etc/hosts' 'javascript:alert(1)' 'https://user@example.org/'; do
                  result=$(printf '%s\\0' "$target" | nc -w 5 -U /home/researcher/.ssh/ssh-open.*)
                  test "$result" = 'open: invalid target' || exit 1
                done
            """)

            desktop.succeed("systemctl start cv")
            client.wait_until_succeeds("curl -fsS http://127.0.0.1:8088/ | cmp - ${../cv/index.html}", timeout=15)
            if viewer == "zathura":
                assert client.succeed("curl -sS -o /dev/null -w '%{http_code}' http://127.0.0.1:8088/default.nix") == "404"
                install_termux()
            desktop.succeed("systemctl stop cv")
            client.wait_until_succeeds("! ss -Hltn 'sport = :8088' | grep -q .", timeout=15)

            remote("exit")
            client.wait_until_succeeds("test -z \"$(ls -A /home/pbizopoulos/runtime)\"", timeout=15)
            desktop.succeed("test ! -e /home/researcher/.ssh/ssh-open.*")
  '';
}
