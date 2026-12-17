import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:grpc/grpc.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart" hide Service;
import "package:island/island/edge.dart";
import "package:island/island/model/deployment.dart";

final class _Hub extends Service {
  _Hub({required bool streams}) {
    $addMethod(
      ServiceMethod<HubDirectoryRequest, HubDirectoryResponse>(
        "Directory",
        (call, request) => Future.value(
          HubDirectoryResponse(directory: SignedDirectory(directory: [1])),
        ),
        false,
        false,
        HubDirectoryRequest.fromBuffer,
        (response) => response.writeToBuffer(),
      ),
    );
    if (streams) {
      $addMethod(
        ServiceMethod<WatchDirectoryRequest, WatchDirectoryResponse>(
          "WatchDirectory",
          (call, request) => Stream.fromIterable([
            for (final version in [2, 3])
              WatchDirectoryResponse(
                directory: SignedDirectory(directory: [version]),
              ),
          ]),
          false,
          true,
          WatchDirectoryRequest.fromBuffer,
          (response) => response.writeToBuffer(),
        ),
      );
    }
  }

  @override
  String get $name => "island.v1.Hub";
}

Future<Deployment> _serving(bool streams) async {
  final server = Server.create(services: [_Hub(streams: streams)]);
  await server.serve(address: InternetAddress.loopbackIPv4, port: 0);
  addTearDown(server.shutdown);
  return Deployment(
    host: "127.0.0.1",
    port: 7443,
    certificate: "",
    hubKey: "",
    hubAddress: "127.0.0.1",
    deliverPort: server.port!,
    edgeKey: "",
    edgeAddress: "127.0.0.1",
    edgePort: 51820,
    prefix: 24,
    coordinatorPort: 7400,
    edgeKem: "",
    hubSigning: const HubSigning(ed25519: "", mlDsa: ""),
    poolFirst: "10.20.0.20",
    poolLast: "10.20.0.99",
  );
}

void main() {
  test("home's directory stream delivers each directory it pushes", () async {
    final at = await _serving(true);
    expect(
      await Edge.watchDirectory(
        at,
        const [],
        "",
      ).map((signed) => signed.directory.first).toList(),
      [2, 3],
    );
  });

  test(
    "an old hub without the stream is still asked for its directory",
    () async {
      final at = await _serving(false);
      await expectLater(
        Edge.watchDirectory(at, const [], "").toList(),
        throwsA(isA<HubStreamless>()),
      );
      expect((await Edge.hubDirectory(at, const [], "")).directory, [1]);
    },
  );
}
