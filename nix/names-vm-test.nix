{
  lib,
  pkgs,
  protocol,
  self,
  ...
}:
let
  inherit (import ./test-fixtures.nix { inherit pkgs; }) hubKey hubPrivate edgeKey;

  island = self.packages.${pkgs.stdenv.hostPlatform.system}.island;

  webPrivate = "MMU7SGVy+qsSkTrbajNp32ZqtcF3c1vUG06k4Fik038=";
  webKey = "VP+pg0wkMLZpMtY6QedzJET/2I6+hc6sNZMDgIdd1jI=";
  link = toString (pkgs.writeText "island-web-psk" "CwiFBZYYBrpEkbg+y57uF2+NAnEz9j2qPQRpnNs4+7k=");

  common = {
    imports = [ self.nixosModules.island ];
    networking.firewall.enable = false;
    environment.systemPackages = [
      pkgs.openssl
      pkgs.wireguard-tools
    ];
  };

  wireguard = address: privateKey: peers: {
    networking.wireguard.interfaces.island = {
      ips = [ "${address}/24" ];
      listenPort = 51820;
      privateKeyFile = toString (pkgs.writeText "island-key" privateKey);
      inherit peers;
    };
  };

  record =
    dns:
    pkgs.writeShellScript "acme-record" ''
      case "$1" in
        present) change="add $2 1 TXT \"$3\"" ;;
        cleanup) change="delete $2 TXT \"$3\"" ;;
      esac
      printf 'server ${dns}\nzone acme.home.example\nupdate %s\nsend\n' "$change" \
        | ${pkgs.dnsutils}/bin/nsupdate -k /etc/island/acme.key
    '';

  updateKey = ''
    key "hub" {
      algorithm hmac-sha256;
      secret "3tkjmViDuaXkKZXX3lYxLwi8ONlV66UI2wMy9sOdOyw=";
    };
  '';
in
{
  flake.output.checks.island-names-vm = pkgs.testers.runNixOSTest {
    name = "island-names";
    globalTimeout = 1800;

    nodes = {
      # The internet: an ACME authority, and the public DNS of home.example, which delegates the two names' challenges
      # to acme.home.example, the one zone the hub may change.
      acme =
        {
          config,
          lib,
          nodes,
          ...
        }:
        let
          own = config.networking.primaryIPAddress;
          zone =
            extra:
            pkgs.writeText "zone" ''
              $TTL 1
              @ IN SOA ns.home.example. admin.home.example. 1 60 60 3600 1
              @ IN NS ns.home.example.
              ${extra}
            '';
          certificates = import "${pkgs.path}/nixos/tests/common/acme/server/snakeoil-certs.nix";
        in
        {
          imports = [ "${pkgs.path}/nixos/tests/common/acme/server" ];
          networking.firewall.enable = false;
          systemd.services.pebble.serviceConfig.ExecStart =
            lib.mkForce "${pkgs.pebble}/bin/pebble -dnsserver ${own}:53 -config ${
              pkgs.writeText "pebble.json" (
                builtins.toJSON {
                  pebble = {
                    listenAddress = "0.0.0.0:443";
                    managementListenAddress = "0.0.0.0:15000";
                    certificate = certificates.${certificates.domain}.cert;
                    privateKey = certificates.${certificates.domain}.key;
                    httpPort = 80;
                    tlsPort = 443;
                    # Short enough for the test to see a renewal, which comes after two thirds of it.
                    profiles.default = {
                      description = "short";
                      validityPeriod = 240;
                    };
                  };
                }
              )
            }";
          services.bind = {
            enable = true;
            # The build has no /run/named/acme.home.example to check.
            checkConfig = false;
            cacheNetworks = [ "any" ];
            forwarders = [ ];
            extraConfig = updateKey;
            zones = {
              "home.example" = {
                master = true;
                file = zone ''
                  ns IN A ${own}
                  acme IN NS ns.home.example.
                  _acme-challenge.notes IN CNAME notes.acme.home.example.
                  _acme-challenge.wiki IN CNAME wiki.acme.home.example.
                  _acme-challenge.gateway IN CNAME gateway.acme.home.example.
                '';
              };
              "acme.home.example" = {
                master = true;
                file = "/run/named/acme.home.example";
                extraConfig = "allow-update { key hub; };";
              };
            };
          };
          systemd.services.bind.preStart = lib.mkBefore "install -m 0600 ${zone ""} /run/named/acme.home.example";
        };

      hub =
        { nodes, ... }:
        {
          imports = [
            common
            (wireguard "10.20.0.1" hubPrivate [
              {
                publicKey = webKey;
                presharedKeyFile = link;
                allowedIPs = [ "10.20.0.2/32" ];
              }
            ])
          ];
          security.pki.certificateFiles = [ nodes.acme.test-support.acme.caCert ];
          # lego asks the zone's name server for the record, and finds the server through the host's own resolver.
          networking.nameservers = lib.mkForce [ nodes.acme.networking.primaryIPAddress ];
          environment.etc."island/acme.key" = {
            mode = "0400";
            text = updateKey;
          };
          services.island.agent = {
            enable = true;
            package = island;
            coordinator = "10.20.0.3";
            hubAddress = "10.20.0.1";
            name = "gateway";
            domain = "home.example";
            publicAddressSources = [ ];
            edge = {
              address = "10.20.0.3";
              publicKey = edgeKey;
            };
            pool = {
              first = "10.20.0.10";
              last = "10.20.0.20";
            };
            # Without a name of its own, which its services' names do not need.
            machines = [
              {
                address = "10.20.0.2";
                publicKey = webKey;
              }
            ];
            services = [
              {
                address = "10.20.0.2";
                name = "Notes";
                url = "https://notes.home.example";
              }
              {
                address = "10.20.0.2";
                name = "wiki";
                url = "https://wiki.home.example";
              }
            ];
            acme = {
              enable = true;
              server = "https://${nodes.acme.test-support.acme.caDomain}/dir";
              command = record nodes.acme.networking.primaryIPAddress;
              resolvers = [ "${nodes.acme.networking.primaryIPAddress}:53" ];
            };
          };
          # The hub serves a name of its own the same way.
          services.island.certificates = {
            enable = true;
            package = island;
            hub = "10.20.0.1";
            names = [ "gateway.home.example" ];
          };
        };

      web =
        { nodes, ... }:
        {
          imports = [
            common
            (wireguard "10.20.0.2" webPrivate [
              {
                publicKey = hubKey;
                presharedKeyFile = link;
                allowedIPs = [ "10.20.0.1/32" ];
                endpoint = "${nodes.hub.networking.primaryIPAddress}:51820";
                persistentKeepalive = 1;
              }
            ])
          ];
          environment.systemPackages = [
            island
            pkgs.grpcurl
            pkgs.socat
          ];
          services.island.certificates = {
            enable = true;
            package = island;
            hub = "10.20.0.1";
            names = [
              "notes.home.example"
              "wiki.home.example"
            ];
          };
          services.traefik = {
            enable = true;
            staticConfigOptions.entryPoints.websecure.address = "10.20.0.2:443";
            dynamicConfigOptions.http = {
              routers = lib.genAttrs [ "notes" "wiki" ] (name: {
                rule = "Host(`${name}.home.example`)";
                service = name;
                tls = { };
              });
              services = {
                notes.loadBalancer.servers = [ { url = "http://127.0.0.1:8001"; } ];
                wiki.loadBalancer.servers = [ { url = "http://127.0.0.1:8002"; } ];
              };
            };
          };
          systemd.services =
            lib.mapAttrs
              (name: port: {
                wantedBy = [ "multi-user.target" ];
                script = "exec ${pkgs.python3}/bin/python3 -m http.server --bind 127.0.0.1 --directory ${pkgs.writeTextDir "index.html" name} ${toString port}";
              })
              {
                notes = 8001;
                wiki = 8002;
              };
        };
    };

    testScript = ''
      import re

      hub.start()
      web.start()
      with subtest("an order that finds no authority does not spoil the next"):
          hub.wait_until_succeeds("journalctl -u island-agent | grep -q 'was not issued to'", timeout=300)
      acme.start()
      acme.wait_for_unit("bind.service")
      acme.wait_for_open_port(443)
      for machine in [hub, web]:
          machine.succeed("systemctl restart island-certificates")
      web.wait_for_unit("traefik.service")
      hub.succeed("curl -sfk https://acme.test:15000/roots/0 > /root/root.pem")

      state = "/var/lib/island-certificates"


      def served(name):
          return hub.succeed(
              f"echo | openssl s_client -connect 10.20.0.2:443 -servername {name} -groups X25519MLKEM768 -CAfile /root/root.pem -verify_hostname {name} -verify_return_error 2>&1"
          )


      def serial(name):
          shown = hub.succeed(
              f"echo | openssl s_client -connect 10.20.0.2:443 -servername {name} 2>/dev/null | openssl x509 -noout -serial"
          )
          return shown.strip()


      def issued(name):
          return int(hub.succeed(f"journalctl -u island-agent | grep -c 'a certificate for {name} was issued' || true"))


      with subtest("a machine has certificates for both its services, and Traefik serves them over a post-quantum key exchange"):
          for name in ["notes", "wiki"]:
              hub.wait_until_succeeds(
                  f"[ \"$(curl -sf --cacert /root/root.pem --resolve {name}.home.example:443:10.20.0.2 https://{name}.home.example/)\" = {name} ]",
                  timeout=180,
              )
              handshake = served(f"{name}.home.example")
              assert re.search("group: *X25519MLKEM768", handshake), handshake

      with subtest("the hub has its own name certified the same way"):
          hub.wait_until_succeeds(f"test -s {state}/gateway.home.example.crt", timeout=180)

      with subtest("only root and Traefik read the keys"):
          for name in ["notes", "wiki"]:
              web.succeed(f"[ \"$(stat -c '%a %U %G' {state}/{name}.home.example.key)\" = '640 root traefik' ]")
              web.succeed(f"runuser -u traefik -- cat {state}/{name}.home.example.key > /dev/null")
              web.fail(f"runuser -u nobody -- cat {state}/{name}.home.example.key")

      with subtest("the hub answers a lost certificate again without a new order"):
          before = issued("wiki.home.example")
          web.succeed(f"rm {state}/wiki.home.example.crt && systemctl restart island-certificates")
          web.wait_until_succeeds(f"test -s {state}/wiki.home.example.crt", timeout=60)
          assert issued("wiki.home.example") == before
          hub.wait_until_succeeds(
              "[ \"$(curl -sf --cacert /root/root.pem --resolve wiki.home.example:443:10.20.0.2 https://wiki.home.example/)\" = wiki ]",
              timeout=30,
          )

      with subtest("a machine gets no certificate for another's name, nor one for its own from an unprivileged port"):
          web.succeed("systemctl stop island-certificates")
          for name in ["gateway.home.example", "other.home.example", "home.example"]:
              web.fail(f"timeout 20 island certificates run --hub 10.20.0.1 --state /tmp/refused --name {name} 2> /tmp/refused.log")
              web.succeed("grep -q 'the hub does not certify this' /tmp/refused.log")
              web.fail(f"test -e /tmp/refused/{name}.crt")
          web.succeed(
              "openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout /dev/null -subj / -addext subjectAltName=DNS:wiki.home.example -outform DER -out /tmp/request.der"
          )
          ask = (
              "grpcurl -plaintext -max-time 60 -import-path ${protocol.lib.proto} -proto island/v1/island.proto"
              " -d \"{\\\"request\\\": \\\"$(base64 -w0 /tmp/request.der)\\\"}\" %s island.v1.Hub/CertifyName 2>&1"
          )
          refused = web.fail(ask % "10.20.0.1:740")
          assert "PermissionDenied" in refused, refused
          # The port is all that was wrong with it.
          web.succeed("systemd-run --unit=root-port socat TCP-LISTEN:7740,bind=127.0.0.1 TCP:10.20.0.1:740,bind=10.20.0.2:700")
          web.wait_until_succeeds("ss -ltn | grep -q 127.0.0.1:7740")
          answered = web.succeed(ask % "127.0.0.1:7740")
          assert "BEGIN CERTIFICATE" in answered, answered
          web.succeed("systemctl start island-certificates")

      with subtest("the hub changes only the zone the challenges are delegated to, and leaves no record in it"):
          for name in ["notes", "wiki", "gateway"]:
              hub.succeed(f"[ -z \"$(${pkgs.dnsutils}/bin/dig +short TXT {name}.acme.home.example @acme)\" ]")

      with subtest("a renewed certificate reaches Traefik without a restart"):
          started = web.succeed("systemctl show -p MainPID -p ExecMainStartTimestampMonotonic traefik.service")
          first = serial("notes.home.example")
          hub.wait_until_succeeds(
              f"now=$(echo | openssl s_client -connect 10.20.0.2:443 -servername notes.home.example 2>/dev/null | openssl x509 -noout -serial) && [ \"$now\" != '{first}' ]",
              timeout=300,
          )
          served("notes.home.example")
          assert web.succeed("systemctl show -p MainPID -p ExecMainStartTimestampMonotonic traefik.service") == started
    '';
  };
}
