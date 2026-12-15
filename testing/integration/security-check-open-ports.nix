let
  pkgs = import ../../pkgs { };
  playosBuild = import ../../default.nix { };
  testTcpPort = 45678;
in
pkgs.testers.runNixOSTest {
  name = "security-check-open-ports";

  nodes = {
    playos = { lib, ... }: {
      imports = [
        playosBuild.components.playosModule
        ../system/fake-rauc-boot.nix
      ];

      config = {
        virtualisation = {
          vlans = [ 1 ];
          memorySize = 2048;
        };

        playos.storage.persistentDataPartition = {
          device = "tmpfs";
          fsType = "tmpfs";
          options = [ "mode=0755" ];
        };

        environment.systemPackages = [
          pkgs.socat
        ];

        services.connman = {
          enable = lib.mkOverride 0 true; # disabled in qemu-vm.nix via mkVMOverride
          # keep connman away from the test vlan
          networkInterfaceBlacklist = lib.mkAfter [ "eth1" ];
        };

        # expose an extra TCP echo service to check that VM<->VM connectivity works
        networking.firewall.allowedTCPPorts = [ testTcpPort ];
        systemd.services.test-tcp-echo = {
          description = "Test TCP echo service";
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          serviceConfig = {
            ExecStart = "${pkgs.socat}/bin/socat TCP-LISTEN:${toString testTcpPort},reuseaddr,fork SYSTEM:'echo ok'";
          };
        };
      };
    };

    scanner = { pkgs, ... }: {
      virtualisation.vlans = [ 1 ];
      environment.systemPackages = [
        pkgs.socat
      ];
    };
  };

  extraPythonPackages = ps: [
    ps.playos-test-helpers
    ps.colorama
    ps.types-colorama
  ];

  testScript = ''
    import re
    from playos_test_helpers import TestPrecondition, TestCheck

    # Processes allowed to hold non-loopback TCP sockets
    ALLOWED_TCP_PROCESSES = {
        "sshd",
    }

    # Processes allowed to hold non-loopback UDP sockets
    ALLOWED_UDP_PROCESSES = {
        "avahi-daemon",
    }

    def parse_listeners(ss_output):
        listeners = {"tcp": [], "udp": []}
        for line in ss_output.splitlines():
            line = line.strip()
            if not line:
                continue
            parts = line.split()
            assert len(parts) >= 5, f"Unexpected ss output line: {line!r}"
            proto = parts[0]
            _, port = parts[4].rsplit(":", 1)
            proc_match = re.search(r'users:\(\("([^"]+)"', line)
            proc = proc_match.group(1) if proc_match else "<unknown>"
            if proto in listeners:
                listeners[proto].append((port, proc))
            else:
                raise AssertionError(f"Unexpected protocol {proto!r} in ss line: {line!r}")
        return listeners

    with TestPrecondition("PlayOS and scanner are running"):
        playos.start()
        scanner.start()

        playos.wait_for_unit("multi-user.target")
        scanner.wait_for_unit("multi-user.target")

    with TestPrecondition("VM-to-VM TCP connectivity works"):
        scanner.wait_until_succeeds("ping -c 1 -W 2 playos", timeout=5)
        playos.wait_for_open_port(${toString testTcpPort})
        scanner.succeed(
            "socat -T 2 /dev/null TCP:playos:${toString testTcpPort},connect-timeout=2",
            timeout=10,
        )
        playos.succeed("systemctl stop test-tcp-echo")

    ss_out = playos.succeed("ss -HtulnpO 'not src 127.0.0.0/8 and not src [::1]'")
    print("Non-loopback listening sockets on PlayOS:\n" + ss_out)
    listeners = parse_listeners(ss_out)
    print(f"Parsed listeners: {listeners}")

    with TestCheck("Only whitelisted processes hold non-loopback TCP sockets") as t:
        for port, proc in listeners["tcp"]:
            t.assertIn(
                proc,
                ALLOWED_TCP_PROCESSES,
                f"Unexpected non-loopback TCP listener on port {port}: {proc}",
            )

    with TestCheck("Only whitelisted processes hold non-loopback UDP sockets") as t:
        for port, proc in listeners["udp"]:
            t.assertIn(
                proc,
                ALLOWED_UDP_PROCESSES,
                f"Unexpected non-loopback UDP listener on port {port}: {proc}",
            )

    with TestCheck("All non-loopback TCP listeners are blocked by the firewall"):
        tcp_ports = sorted({port for port, _ in listeners["tcp"]})
        for port in tcp_ports:
            scanner.fail(
                f"socat -T 2 /dev/null TCP:playos:{port},connect-timeout=2",
                timeout=10,
            )
  '';
}
