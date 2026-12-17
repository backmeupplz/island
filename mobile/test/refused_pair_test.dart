import "dart:async";
import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:grpc/grpc.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart" hide Service;
import "package:island/island/edge.dart";

final class Refusing extends Service {
  Refusing() {
    $addMethod(
      ServiceMethod<PairRequest, PairResponse>(
        "Pair",
        (call, request) {
          _paired++;
          return Future<PairResponse>.error(
            const GrpcError.permissionDenied(
              "a limited member pairs only with the hub",
            ),
          );
        },
        false,
        false,
        PairRequest.fromBuffer,
        (response) => response.writeToBuffer(),
      ),
    );
    $addMethod(
      ServiceMethod<WatchMembersRequest, WatchMembersResponse>(
        "WatchMembers",
        (call, request) => watching(),
        false,
        true,
        WatchMembersRequest.fromBuffer,
        (response) => response.writeToBuffer(),
      ),
    );
  }

  var _paired = 0;
  var _open = 0;

  int get paired => _paired;

  int get open => _open;

  @override
  String get $name => "island.v1.Island";

  Stream<WatchMembersResponse> watching() async* {
    _open++;
    try {
      while (true) {
        yield WatchMembersResponse();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    } finally {
      _open--;
    }
  }
}

const base = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=";

ClientChannel channelTo(int port) => ClientChannel(
  "127.0.0.1",
  port: port,
  options: const ChannelOptions(
    credentials: ChannelCredentials.insecure(),
    connectTimeout: Duration(seconds: 10),
    keepAlive: ClientKeepAliveOptions(
      pingInterval: Duration(seconds: 30),
      timeout: Duration(seconds: 10),
      permitWithoutCalls: true,
    ),
  ),
);

void main() {
  late Refusing refusing;
  late Server server;

  setUp(() async {
    refusing = Refusing();
    server = Server.create(services: [refusing]);
    await server.serve(address: InternetAddress.loopbackIPv4, port: 0);
  });

  tearDown(() => server.shutdown());

  test(
    "thousands of refused pairs leave no channel or memory behind",
    () async {
      Future<void> refused() async {
        final channel = channelTo(server.port!);
        try {
          await Edge.client(channel, base).pair(PairRequest());
          fail("the pair was not refused");
        } on GrpcError catch (error) {
          expect(error.code, StatusCode.permissionDenied);
        } finally {
          await channel.shutdown();
        }
      }

      for (var round = 0; round < 500; round++) {
        await refused();
      }
      final settled = ProcessInfo.currentRss;
      for (var round = 0; round < 3000; round++) {
        await refused();
      }
      final grown = ProcessInfo.currentRss - settled;
      expect(refusing.$name, "island.v1.Island");
      expect(refusing.paired, 3500);
      expect(grown, lessThan(48 * 1024 * 1024), reason: "grew by $grown bytes");
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );

  test("a watch closed before it starts leaves no stream open", () async {
    for (var round = 0; round < 300; round++) {
      final channel = channelTo(server.port!);
      final call = Edge.client(
        channel,
        base,
      ).watchMembers(WatchMembersRequest());
      final subscription = call.listen((_) {}, onError: (Object _) {});
      await subscription.cancel();
      await call.cancel();
      await channel.terminate();
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(refusing.open, 0);
  });
}
