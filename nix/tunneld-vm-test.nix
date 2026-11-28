{
  lib,
  pkgs,
  self,
  ...
}:
let
  fixtures = import ./test-fixtures.nix { inherit pkgs; };
  inherit (fixtures) hubKey edgeKey linkKey;

  island = self.packages.${pkgs.stdenv.hostPlatform.system}.island;
  psk = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=";

  machine = address: privateKey: {
    networking.firewall.enable = false;
    environment.systemPackages = [
      pkgs.wireguard-tools
      pkgs.netcat
    ];
    networking.wireguard.interfaces.island = {
      ips = [ "${address}/24" ];
      listenPort = 51820;
      privateKeyFile = toString (pkgs.writeText "island-key" privateKey);
      peers = [ ];
    };
  };
in
{
  flake.output.checks = lib.mkIf (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
    island-tunneld-vm = pkgs.testers.runNixOSTest {
      name = "island-tunneld";

      nodes = {
        hub = machine "10.66.0.1" fixtures.hubPrivate;
        edge = machine "10.66.0.3" fixtures.edgePrivate;
        member = {
          imports = [ self.nixosModules.island ];
          networking.firewall.enable = false;
          environment.systemPackages = [
            pkgs.wireguard-tools
            pkgs.netcat
            pkgs.nftables
            pkgs.jq
          ];
          services.resolved.enable = true;
          users.users = lib.genAttrs [ "alice" "bob" "carol" ] (_: {
            isNormalUser = true;
          });
          services.island.tunnel = {
            enable = true;
            package = island;
            users = [
              "alice"
              "bob"
            ];
            forgetAfter = 5;
          };
          security.polkit.extraConfig = ''
            polkit.addRule(function(action, subject) {
              if (action.id == "dev.island.sign") {
                var asked = action.lookup("reason") == "Admit laptop";
                return subject.user == "alice" && asked ? polkit.Result.YES : polkit.Result.NO;
              }
            });
          '';
        };
      };

      testScript =
        { nodes, ... }:
        let
          hubIp = nodes.hub.networking.primaryIPAddress;
          edgeIp = nodes.edge.networking.primaryIPAddress;
        in
        ''
          import base64
          import hashlib
          import json

          start_all()
          member.wait_for_unit("island-tunnel.service")
          member.wait_for_file("/run/island/tunnel.sock")

          def call(user, request, ok=True):
              encoded = base64.b64encode(json.dumps(request).encode()).decode()
              command = f"echo {encoded} | base64 -d | runuser -u {user} -- island tunneld call"
              status, output = member.execute(command)
              assert (status == 0) == ok, f"{request['call']} as {user}: {status} {output}"
              return json.loads(output) if output.strip() else None

          private = member.succeed("wg genkey").strip()
          public = member.succeed(f"echo {private} | wg pubkey").strip()
          for machine in [hub, edge]:
              machine.wait_for_unit("wireguard-island.service")
              machine.succeed(f"wg set island peer {public} preshared-key ${linkKey} allowed-ips 10.66.0.10/32")
          member.succeed("systemd-run --unit listen nc -lk 9000")
          edge.succeed("systemd-run --unit service nc -lk 7400 && systemd-run --unit other nc -lk 8080")

          def peer(key, allowed, endpoint):
              return f"\n[Peer]\nPublicKey = {key}\nPresharedKey = ${psk}\nAllowedIPs = {allowed}\nEndpoint = {endpoint}:51820\nPersistentKeepalive = 5\n"

          config = f"[Interface]\nPrivateKey = {private}\nAddress = 10.66.0.10/24\nDNS = 10.66.0.1\n" + peer("${hubKey}", "10.66.0.0/24", "${hubIp}") + peer("${edgeKey}", "10.66.0.3/32", "${edgeIp}")

          with subtest("only the group island reaches the socket"):
              member.succeed("[ \"$(stat -c '%a %U %G' /run/island/tunnel.sock)\" = '660 root island' ]")
              member.succeed("[ \"$(stat -c '%a %U' /var/lib/island-tunnel)\" = '700 root' ]")
              call("carol", {"call": "running"}, ok=False)
              assert call("alice", {"call": "running"})["digest"] is None

          with subtest("a configuration is applied through the helper and reaches the hub"):
              call("alice", {"call": "apply", "config": config}, ok=False)
              call("alice", {"call": "apply", "config": config.replace("10.66.0.3/32", "0.0.0.0/0"), "edge": "10.66.0.3"}, ok=False)
              member.fail("ip link show island")
              assert call("alice", {"call": "apply", "config": config, "edge": "10.66.0.3"})["reply"] == "done"
              member.succeed("ip -4 -o addr show island | grep -q '10.66.0.10/24'")
              member.succeed("ip route show dev island | grep -q '^10.66.0.3 '")
              member.wait_until_succeeds("ping -c1 -W1 10.66.0.1", timeout=60)
              hub.succeed("ping -c1 -W2 10.66.0.10")
              assert call("bob", {"call": "running"})["digest"] == hashlib.sha256(config.encode()).hexdigest()
              member.succeed("resolvectl dns island | grep -q '10.66.0.1'")
              member.succeed("resolvectl domain island | grep -qF '~.'")
              seen = call("alice", {"call": "handshakes"})["handshakes"]
              assert seen["${hubKey}"] > 1_000_000_000_000, seen
              assert call("alice", {"call": "apply", "config": config, "edge": "10.66.0.3"})["reply"] == "done"
              member.succeed("ping -c1 -W2 10.66.0.1")

          with subtest("the edge filter lets out only the coordinator's port and lets in only its replies"):
              member.succeed("nft list table ip island | grep -q 'iifname \"island\"'")
              member.wait_until_succeeds("nc -z -w3 10.66.0.3 7400", timeout=30)
              member.fail("nc -z -w3 10.66.0.3 8080")
              member.fail("ping -c2 -W1 10.66.0.3")
              hub.succeed("nc -z -w3 10.66.0.10 9000")
              edge.fail("nc -z -w3 10.66.0.10 9000")
              edge.succeed("systemctl stop service")
              hub.succeed("nc -z -w3 -p 7400 10.66.0.10 9000")
              edge.fail("nc -z -w3 -p 7400 10.66.0.10 9000")
              edge.fail("ping -c2 -W1 10.66.0.10")

          with subtest("ML-KEM-768 and X25519 answer as on the other platforms"):
              made = call("alice", {"call": "kemKeyPair"})
              sealed = call("bob", {"call": "kemEncapsulate", "public": made["public"]})
              call("bob", {"call": "kemDecapsulate", "handle": made["handle"], "ciphertext": sealed["ciphertext"]}, ok=False)
              opened = call("alice", {"call": "kemDecapsulate", "handle": made["handle"], "ciphertext": sealed["ciphertext"]})
              assert opened["secret"] == sealed["secret"]
              call("alice", {"call": "kemDecapsulate", "handle": made["handle"], "ciphertext": sealed["ciphertext"]}, ok=False)
              one = call("alice", {"call": "keyPair"})
              two = call("alice", {"call": "keyPair"})
              assert call("alice", {"call": "publicKey", "private": one["private"]})["public"] == one["public"]
              left = call("alice", {"call": "x25519", "private": one["private"], "peer": two["public"]})["shared"]
              right = call("alice", {"call": "x25519", "private": two["private"], "peer": one["public"]})["shared"]
              assert left == right

          with subtest("the helper keeps each user's lock key and signs only with polkit's yes"):
              assert call("alice", {"call": "lockPublic"})["lock"] is None
              message = base64.b64encode(b"island/v1 roster").decode()
              refused = call("alice", {"call": "lockSign", "message": message, "reason": "Admit laptop"}, ok=False)
              assert refused["code"] == "nolock", refused
              made = call("alice", {"call": "lockCreate"})["lock"]
              assert call("alice", {"call": "lockCreate"})["lock"] == made
              assert call("alice", {"call": "lockPublic"})["lock"] == made
              uid = member.succeed("id -u alice").strip()
              member.succeed(f"[ \"$(stat -c '%a %U' /var/lib/island-tunnel/lock-{uid})\" = '600 root' ] && [ \"$(stat -c %s /var/lib/island-tunnel/lock-{uid})\" = 64 ]")
              member.fail("runuser -u alice -- cat /var/lib/island-tunnel/lock-" + uid)
              signed = call("alice", {"call": "lockSign", "message": message, "reason": "Admit laptop"})
              refused = call("alice", {"call": "lockSign", "message": message, "reason": "Remove phone"}, ok=False)
              assert refused["code"] == "cancelled", refused
              verify = {"call": "lockVerify", "ed25519Public": made["ed25519"], "mlDsaPublic": made["mlDsa"], "message": message, "ed25519Signature": signed["ed25519"], "mlDsaSignature": signed["mlDsa"]}
              assert call("bob", verify)["valid"] is True
              assert call("bob", dict(verify, message=base64.b64encode(b"something else").decode()))["valid"] is False
              theirs = call("bob", {"call": "lockCreate"})["lock"]
              assert theirs != made
              refused = call("bob", {"call": "lockSign", "message": message, "reason": "Admit laptop"}, ok=False)
              assert refused["code"] == "cancelled", refused

          with subtest("the recovery phrase's seeds sign without polkit"):
              seeds = base64.b64encode(bytes(range(64))).decode()
              public = call("bob", {"call": "lockPublicFromSeeds", "seeds": seeds})["lock"]
              assert call("carol", {"call": "lockPublicFromSeeds", "seeds": seeds}, ok=False) is None
              signed = call("bob", {"call": "lockSignWithSeeds", "seeds": seeds, "message": message})
              assert call("bob", {"call": "lockVerify", "ed25519Public": public["ed25519"], "mlDsaPublic": public["mlDsa"], "message": message, "ed25519Signature": signed["ed25519"], "mlDsaSignature": signed["mlDsa"]})["valid"] is True
              call("bob", {"call": "lockPublicFromSeeds", "seeds": base64.b64encode(bytes(32)).decode()}, ok=False)

          with subtest("the app's secrets stay with the helper, each user's apart, root only"):
              assert call("alice", {"call": "secretWrite", "key": "island.private-key", "value": "kept"})["reply"] == "done"
              assert call("alice", {"call": "secretRead", "key": "island.private-key"})["value"] == "kept"
              assert call("bob", {"call": "secretRead", "key": "island.private-key"}).get("value") is None
              member.succeed(f"[ \"$(stat -c '%a %U' /var/lib/island-tunnel/secrets-{uid})\" = '700 root' ]")
              member.succeed(f"[ \"$(stat -c '%a %U' /var/lib/island-tunnel/secrets-{uid}/*)\" = '600 root' ]")
              member.fail(f"runuser -u alice -- ls /var/lib/island-tunnel/secrets-{uid}")
              assert call("alice", {"call": "secretDelete", "key": "island.private-key"})["reply"] == "done"
              assert call("alice", {"call": "secretRead", "key": "island.private-key"}).get("value") is None

          with subtest("a silent app loses its direct neighbours, keeping home and the edge"):
              neighbour = member.succeed("wg genkey | wg pubkey").strip()
              wider = config + f"\n[Peer]\nPublicKey = {neighbour}\nAllowedIPs = 10.66.0.11/32\n"
              call("alice", {"call": "apply", "config": wider, "edge": "10.66.0.3"})
              member.succeed(f"wg show island peers | grep -qF '{neighbour}'")
              member.wait_until_succeeds(f"! wg show island peers | grep -qF '{neighbour}'", timeout=30)
              member.succeed("[ \"$(wg show island peers | wc -l)\" = 2 ]")
              member.succeed("ping -c1 -W2 10.66.0.1")
              assert call("alice", {"call": "running"})["digest"] is None

          with subtest("down removes the interface and the filter"):
              assert call("bob", {"call": "down"})["reply"] == "done"
              member.fail("ip link show island")
              member.fail("nft list table ip island")
              assert call("alice", {"call": "running"})["digest"] is None
        '';
    };
  };
}
