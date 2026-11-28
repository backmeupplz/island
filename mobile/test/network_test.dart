import "dart:convert";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_secure_storage/flutter_secure_storage.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/edge.dart";
import "package:island/island/keeper.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/network.dart";
import "package:island/join/model/invitation.dart";
import "package:island/join/model/joining.dart";

List<int> _sequence(int size, int Function(int) step) => [
  for (var at = 0; at < size; at++) step(at) % 256,
];

String _base64(int size, int Function(int) step) =>
    base64Encode(_sequence(size, step));

Map<String, Object?> _vector() {
  final body = _base64(100, (at) => at * 7);
  final lines = [
    for (var at = 0; at < body.length; at += 64)
      body.substring(at, at + 64 > body.length ? body.length : at + 64),
  ];
  return {
    "host": "203.0.113.10",
    "port": 7443,
    "certificate":
        "-----BEGIN CERTIFICATE-----\n${lines.join("\n")}\n"
        "-----END CERTIFICATE-----\n",
    "hubKey": "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=",
    "hubAddress": "10.66.0.1",
    "edgeKey": "mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8=",
    "edgeAddress": "10.66.0.3",
    "edgeName": "edge",
    "edgePort": 51820,
    "prefix": 24,
    "coordinatorPort": 7400,
    "edgeKem": _base64(1184, (at) => at),
    "hubSigning": {
      "ed25519": _base64(32, (at) => at + 1),
      "mlDsa": _base64(1952, (at) => at * 3),
    },
    "poolFirst": "10.66.0.10",
    "poolLast": "10.66.0.200",
    "machines": [
      {
        "name": "server",
        "address": "10.66.0.2",
        "publicKey": "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=",
      },
    ],
    "lockKeys": [
      {
        "name": "phone",
        "ed25519": _base64(32, (at) => at * 5),
        "mlDsa": _base64(1952, (at) => at * 11),
      },
      {
        "name": "recovery",
        "ed25519": _base64(32, (at) => at * 13),
        "mlDsa": _base64(1952, (at) => at * 17),
        "recovery": true,
      },
    ],
    "minRosterVersion": 3,
    "rosterDigest": _sequence(
      32,
      (at) => at,
    ).map((byte) => byte.toRadixString(16).padLeft(2, "0")).join(),
  };
}

const _digest = "hxutZjEsgUsnQwTZjcWltcruE3zIaDQDqFg6wBzw1qU";
const _code = "00112233445566778899aabbccddeeff0011223344556677";
const _invite =
    "island:enrol?code=$_code&edge=203.0.113.10%3A7443&network=$_digest";

Deployment _deployment() => Deployment.fromJson(_vector());

void main() {
  test("the shared vector encodes to the bytes the coordinator serves", () {
    final at = _deployment();
    expect(at.encoded.length, 7568);
    expect(at.digest, _digest);
    expect(
      requestToken(_code)
          .map((byte) => byte.toRadixString(16).padLeft(2, "0"))
          .join(),
      "41cce86e7ddfda8770fcdc7553927b3172036b7b8a85fba9142873a8ae98e1b4",
    );
    expect(at.deliverPort, 740);
  });

  test("a stored descriptor decodes to the deployment it came from", () {
    final at = _deployment();
    expect(DeploymentNetwork.decoded(at.encoded), at);
    expect(DeploymentNetwork.decoded([...at.encoded, 0xb8, 0x01, 0x01]), null);
    expect(
      DeploymentNetwork.decoded([0x08, 0x02, ...at.encoded.skip(2)]),
      null,
    );
    expect(
      DeploymentNetwork.decoded(at.copyWith(edgeKem: "AAAA").encoded),
      null,
    );
  });

  test("any one change to the network moves its digest", () {
    final at = _deployment();
    final changed = <Deployment>[
      at.copyWith(host: "203.0.113.11"),
      at.copyWith(port: 7444),
      at.copyWith(certificate: ""),
      at.copyWith(hubKey: "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao="),
      at.copyWith(hubAddress: "10.66.0.4"),
      at.copyWith(edgeKey: "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao="),
      at.copyWith(edgeAddress: "10.66.0.5"),
      at.copyWith(edgeName: "rented"),
      at.copyWith(edgePort: 51821),
      at.copyWith(prefix: 16),
      at.copyWith(coordinatorPort: 7402),
      at.copyWith(edgeKem: _base64(1184, (at) => at + 1)),
      at.copyWith(
        hubSigning: at.hubSigning.copyWith(ed25519: _base64(32, (at) => at)),
      ),
      at.copyWith(
        hubSigning: at.hubSigning.copyWith(mlDsa: _base64(1952, (at) => at)),
      ),
      at.copyWith(poolFirst: "10.66.0.11"),
      at.copyWith(poolLast: "10.66.0.201"),
      at.copyWith(machines: const IListConst([])),
      at.copyWith(lockKeys: at.lockKeys.removeAt(1)),
      at.copyWith(minRosterVersion: 4),
      at.copyWith(deliverPort: 741),
      at.copyWith(rosterDigest: ""),
    ];
    final digests = {at.digest, for (final each in changed) each.digest};
    expect(digests.length, changed.length + 1);
  });

  test("an invitation reads the same from a QR code and as text", () {
    final at = _deployment();
    const expected = Invitation.code(
      _code,
      network: NetworkPointer(
        host: "203.0.113.10",
        port: 7443,
        digest: _digest,
      ),
    );
    expect(Invitation.payload(_code, at: at), _invite);
    expect(Invitation.scanned(_invite), expected);
    expect(Invitation.scanned("  $_invite\n"), expected);
    expect(
      Invitation.scanned(Invitation.payload(_code)),
      const Invitation.code(_code),
    );
    final v6 = at.copyWith(host: "2001:db8::1");
    expect(
      Invitation.scanned(Invitation.payload(_code, at: v6)),
      Invitation.code(
        _code,
        network: NetworkPointer(
          host: "2001:db8::1",
          port: 7443,
          digest: v6.digest,
        ),
      ),
    );
    expect(
      Invitation.scanned("island:enrol?code=$_code&edge=203.0.113.10"),
      null,
    );
    expect(
      Invitation.scanned(
        "island:enrol?code=$_code&edge=203.0.113.10%3A7443&network=short",
      ),
      null,
    );
    expect(Invitation.scanned("https://example.org/enrol?code=$_code"), null);
    expect(Invitation.scanned("0427"), null);
  });

  group("the stored network", () {
    setUp(() => Keeper.store = const DeviceStore());
    final at = _deployment();
    final json = jsonEncode(_vector());
    Future<String?> none() async => null;
    Future<String?> baked() async => json;

    test(
      "a build with a deployment seeds it and leaves membership alone",
      () async {
        final membership = base64Encode(
          Membership(address: "10.66.0.20").writeToBuffer(),
        );
        FlutterSecureStorage.setMockInitialValues({
          "island.private-key": "private",
          "island.membership": membership,
          "island.edge-base": "base",
        });
        expect(await Edge(baked: baked).deployment(), at);
        expect(await const Keeper().network(), at.encoded);
        final kept = await const Keeper().read();
        expect(kept, isA<HeldMember>());
        expect((kept as HeldMember).privateKey, "private");
        expect(kept.membership.address, "10.66.0.20");
      },
    );

    test("a later public build finds what the earlier one stored", () async {
      FlutterSecureStorage.setMockInitialValues({});
      await Edge(baked: baked).deployment();
      final public = Edge(baked: none);
      expect(await public.deployment(), at);
      expect((await public.target(const Invitation.pin("0427"))).at, at);
      final same = await public.target(
        const Invitation.code(
          _code,
          network: NetworkPointer(
            host: "203.0.113.10",
            port: 7443,
            digest: _digest,
          ),
        ),
      );
      expect(same.at, at);
      expect(same.fetched, null);
    });

    test("a public build that knows no island asks for an invite", () async {
      FlutterSecureStorage.setMockInitialValues({});
      final public = Edge(baked: none);
      expect(await public.deployment(), null);
      await expectLater(
        public.target(const Invitation.pin("0427")),
        throwsA(
          isA<JoinRefused>().having(
            (refusal) => refusal.problem,
            "problem",
            JoinRefused.unknown,
          ),
        ),
      );
      await expectLater(
        public.target(const Invitation.code("old")),
        throwsA(
          isA<JoinRefused>().having(
            (refusal) => refusal.problem,
            "problem",
            JoinRefused.older,
          ),
        ),
      );
    });

    test("a build with a deployment refuses another island's invite", () async {
      FlutterSecureStorage.setMockInitialValues({});
      await expectLater(
        Edge(baked: baked).target(
          const Invitation.code(
            _code,
            network: NetworkPointer(
              host: "198.51.100.7",
              port: 7443,
              digest: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            ),
          ),
        ),
        throwsA(
          isA<JoinRefused>().having(
            (refusal) => refusal.problem,
            "problem",
            JoinRefused.another,
          ),
        ),
      );
    });

    test("a rebuilt deployment replaces the stored one", () async {
      FlutterSecureStorage.setMockInitialValues({});
      await Edge(baked: baked).deployment();
      final moved = {..._vector(), "host": "203.0.113.20"};
      Future<String?> rebuilt() async => jsonEncode(moved);
      await Edge(baked: rebuilt).deployment();
      expect((await Edge(baked: none).deployment())?.host, "203.0.113.20");
    });
  });
}
