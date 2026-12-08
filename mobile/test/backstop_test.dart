import "dart:async";
import "dart:io";
import "dart:typed_data";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_secure_storage/flutter_secure_storage.dart";
import "package:flutter_test/flutter_test.dart";
import "package:grpc/grpc.dart";
import "package:grpc/grpc_connection_interface.dart" show ClientChannelBase;
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/follow/streams.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/store/sampler.dart";
import "package:island_tunnel/island_tunnel.dart";

const _psk = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=";
// Sorts before this device's own key, so only an event or the backstop pairs
// with it, never the two-minute pairing policy.
const _neighbour = "AAAAneighbour+0xTotzw2wlKEh1zJis856G4Vi4toOX=";
const _own = "zzzzown+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw=";
// Sorts before the neighbour's key, so the two-minute pairing policy pairs
// with it too.
const _ownFirst = "0000own+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw=";

const _plan = Plan(
  privateKey: "private=",
  address: "10.20.0.22",
  prefix: 24,
  dns: "10.20.0.1",
  hub: Side(
    publicKey: "hub=",
    presharedKey: _psk,
    allowedIps: IListConst(["10.20.0.0/24"]),
  ),
  edge: Side(
    publicKey: "edge=",
    presharedKey: _psk,
    allowedIps: IListConst(["10.20.0.3/32"]),
  ),
  neighbours: IListConst([
    Fellow(
      name: "laptop",
      address: "10.20.0.30",
      publicKey: _neighbour,
      presharedKey: _psk,
    ),
  ]),
);

const _at = Deployment(
  host: "203.0.113.3",
  port: 7443,
  certificate: "",
  hubKey: "hub=",
  hubAddress: "10.20.0.1",
  edgeKey: "edge=",
  edgeAddress: "10.20.0.3",
  edgePort: 51820,
  prefix: 24,
  coordinatorPort: 7400,
  edgeKem: "",
  hubSigning: HubSigning(ed25519: "", mlDsa: ""),
  poolFirst: "10.20.0.20",
  poolLast: "10.20.0.99",
);

/// A tunnel that pushes (so nothing reads it on a timer) and whose applies
/// and pairings fail while `_failing`.
final class _Tunnel implements TunnelPlatform, TunnelSystem, TunnelEvents {
  var _failing = true;
  var _applies = 0;
  var _pairings = 0;
  var _backstops = 0;
  String? _runs;

  @override
  Future<bool> applyChosen(String config, {String? edge}) async {
    _applies++;
    if (_failing) {
      throw StateError("the system refused the configuration");
    }
    _runs = config.digest;
    return true;
  }

  @override
  Future<Uint8List> x25519(String private, String peer) {
    if (peer == _neighbour) {
      _pairings++;
    }
    return Future.error(StateError("no answer"));
  }

  @override
  Future<bool> wanted() async => true;

  @override
  Future<TunnelState?> state() async => TunnelState.disconnected;

  @override
  Future<String?> running() async => _runs;

  @override
  Future<String?> lastError() async => null;

  @override
  Future<void> down() async {}

  @override
  Future<Map<String, int>> handshakes() async => const {};

  @override
  Future<bool> pushes() async => true;

  @override
  Stream<TunnelEvent> events() =>
      Stream.fromFuture(Completer<TunnelEvent>().future);

  @override
  Future<void> log(String category, String message, {bool error = false}) {
    if (message.startsWith("pairing with laptop") &&
        message.endsWith("(backstop)")) {
      _backstops++;
    }
    return Future.value();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _member = Held.member(
  privateKey: "private=",
  membership: Membership(address: "10.20.0.22"),
  edgeBase: "",
);

Store<T> _fixed<T>(T value) =>
    Store<T>.accum((_) => value, debugLabel: "fixed$T");

void main() {
  late _Tunnel tunnel;
  setUp(() {
    tunnel = _Tunnel();
    IslandTunnel.platform = tunnel;
    FlutterSecureStorage.setMockInitialValues({});
  });

  Scope made({String own = _own}) {
    final scope = Scope(
      overrides: {
        MappingStoreOverride(from: plan, to: _fixed<Plan?>(_plan)),
        MappingStoreOverride(from: deployment, to: _fixed<Deployment?>(_at)),
        MappingStoreOverride(from: ownKey, to: _fixed<String?>(own)),
        MappingStoreOverride(from: approved, to: _fixed(true)),
        MappingStoreOverride(from: held, to: _fixed<Held>(_member)),
      },
    )..read(linkSampler);
    addTearDown(scope.dispose);
    return scope;
  }

  const minute = Duration(minutes: 1);
  const quiet = Duration(minutes: 10);

  group("the restart chain", () {
    testWidgets("a failed apply gets one backstop retry, then waits for an "
        "event", (tester) async {
      final scope = made()..read(applied);
      activeSet(scope, true);
      await tester.pump();
      final first = tunnel._applies;
      expect(first, greaterThan(0));
      await tester.pump(minute);
      expect(tunnel._applies, first + 1);
      await tester.pump(quiet);
      expect(tunnel._applies, first + 1);

      networkChanged(scope, const IListConst([]));
      await tester.pump();
      expect(tunnel._applies, first + 2);
      await tester.pump(minute);
      expect(tunnel._applies, first + 3);
      await tester.pump(quiet);
      expect(tunnel._applies, first + 3);
    });

    testWidgets("a tunnel that will not start gets one backstop attempt, then "
        "waits for an event", (tester) async {
      tunnel._failing = false;
      final scope = made()..read(applied);
      activeSet(scope, true);
      await tester.pump();
      expect(scope.read(applied).config, isNotNull);
      // Both links answer, so the watchdog (the link chains' backstop) stays
      // out of this.
      final now = DateTime.now().millisecondsSinceEpoch;
      handshakesRead(scope, {"hub=": now, "edge=": now});
      await tester.pump();
      tunnel
        .._failing = true
        .._runs = null;
      final up = tunnel._applies;
      tunnelRead(scope, (digest: null));
      await tester.pump(const Duration(seconds: 1));
      expect(tunnel._applies, up + 1);
      await tester.pump(minute);
      expect(tunnel._applies, up + 2);
      await tester.pump(quiet);
      expect(tunnel._applies, up + 2);

      deviceWoke(scope);
      await tester.pump();
      expect(tunnel._applies, up + 3);
      await tester.pump(minute);
      expect(tunnel._applies, up + 4);
      await tester.pump(quiet);
      expect(tunnel._applies, up + 4);
    });

    testWidgets("switching off cancels a pending backstop", (tester) async {
      final scope = made()..read(applied);
      activeSet(scope, true);
      await tester.pump();
      final first = tunnel._applies;
      activeSet(scope, false);
      await tester.pump(quiet);
      expect(tunnel._applies, first);
    });
  });

  group("a failed neighbour pairing", () {
    testWidgets("gets one backstop try, then waits for an event", (
      tester,
    ) async {
      final scope = made()
        ..read(active)
        ..read(pairing);
      activeSet(scope, true);
      await tester.pump();
      fellowPairingDue(scope, _neighbour);
      await tester.pump();
      expect(tunnel._pairings, 1);
      await tester.pump(minute);
      expect(tunnel._pairings, 2);
      await tester.pump(quiet);
      expect(tunnel._pairings, 2);

      networkChanged(scope, const IListConst([]));
      await tester.pump();
      expect(tunnel._pairings, 3);
      await tester.pump(minute);
      expect(tunnel._pairings, 4);
      await tester.pump(quiet);
      expect(tunnel._pairings, 4);
    });

    testWidgets("switching off cancels a pending backstop", (tester) async {
      final scope = made()
        ..read(active)
        ..read(pairing);
      activeSet(scope, true);
      await tester.pump();
      fellowPairingDue(scope, _neighbour);
      await tester.pump();
      expect(tunnel._pairings, 1);
      activeSet(scope, false);
      await tester.pump(quiet);
      expect(tunnel._pairings, 1);
      expect(tunnel._backstops, 0);

      // Nothing carries over: the next failure after switching on arms its
      // one backstop.
      activeSet(scope, true);
      await tester.pump();
      fellowPairingDue(scope, _neighbour);
      await tester.pump();
      expect(tunnel._pairings, 2);
      await tester.pump(minute);
      expect(tunnel._pairings, 3);
      expect(tunnel._backstops, 1);
    });

    testWidgets("the two-minute pairing policy still runs and is not counted "
        "as a backstop try", (tester) async {
      final scope = made(own: _ownFirst)
        ..read(active)
        ..read(pairing);
      activeSet(scope, true);
      await tester.pump();
      fellowPairingDue(scope, _neighbour);
      await tester.pump();
      final first = tunnel._pairings;
      expect(first, greaterThan(0));
      expect(tunnel._backstops, 0);
      await tester.pump(minute);
      expect(tunnel._pairings, first + 1);
      expect(tunnel._backstops, 1);
      // The policy pairs every two minutes: five times in the quiet window,
      // none of them a backstop, and none arms one.
      await tester.pump(quiet);
      expect(tunnel._pairings, first + 1 + 5);
      expect(tunnel._backstops, 1);

      networkChanged(scope, const IListConst([]));
      await tester.pump();
      await tester.pump(minute);
      expect(tunnel._backstops, 2);
      await tester.pump(quiet);
      expect(tunnel._backstops, 2);
    });
  });

  group("the edge stream", () {
    testWidgets("a broken stream is reopened once by its backstop, then waits "
        "for an event", (tester) async {
      final edge = _Unreachable();
      final scope = Scope(
        overrides: {
          MappingStoreOverride(from: deployment, to: _fixed<Deployment?>(_at)),
          MappingStoreOverride(from: held, to: _fixed<Held>(_member)),
          MappingStoreOverride(
            from: edgeChannel,
            to: _fixed<ClientChannelBase Function(Deployment)>(
              (_) => ClientTransportConnectorChannel(
                edge,
                options: const ChannelOptions(
                  credentials: ChannelCredentials.insecure(),
                ),
              ),
            ),
          ),
        },
      );
      addTearDown(scope.dispose);
      scope
        ..read(active)
        ..read(streams);
      activeSet(scope, true);
      await tester.pump();
      expect(edge._opened, 1);
      await tester.pump(minute);
      expect(edge._opened, 2);
      await tester.pump(quiet);
      expect(edge._opened, 2);

      networkChanged(scope, const IListConst([]));
      await tester.pump();
      expect(edge._opened, 3);
      await tester.pump(minute);
      expect(edge._opened, 4);
      await tester.pump(quiet);
      expect(edge._opened, 4);

      networkChanged(scope, const IListConst([]));
      await tester.pump();
      expect(edge._opened, 5);
      activeSet(scope, false);
      await tester.pump(quiet);
      expect(edge._opened, 5);
    });
  });
}

/// An edge that never answers: every connection fails at once.
final class _Unreachable implements ClientTransportConnector {
  var _opened = 0;

  @override
  Future<Never> connect() {
    _opened++;
    return Future.error(const SocketException("the edge does not answer"));
  }

  @override
  Future<void> get done => Completer<void>().future;

  @override
  void shutdown() {}

  @override
  String get authority => "edge";
}
