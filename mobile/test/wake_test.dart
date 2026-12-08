import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_secure_storage/flutter_secure_storage.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/follow/wake.dart";
import "package:island/island/store/sampler.dart";
import "package:island/logs/model/shipped.dart";
import "package:island/logs/store/shipping.dart";
import "package:island_tunnel/island_tunnel.dart";

final class _Quiet implements TunnelPlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Rejoining extends Rejoiner {
  _Rejoining(this.steps);

  final List<String> steps;

  @override
  Future<bool> rejoin(StoreAcc<Object?> ctx) async {
    await Future<void>.delayed(Duration.zero);
    steps.add("rejoin");
    return true;
  }
}

void main() {
  setUp(() => IslandTunnel.platform = _Quiet());

  ({Scope scope, List<String> steps}) chain() {
    final steps = <String>[];
    final fake = Store<Rejoiner>.accum(
      (_) => _Rejoining(steps),
      debugLabel: "fakeRejoiner",
    );
    final scope =
        Scope(
            overrides: {MappingStoreOverride(from: rejoiner, to: fake)},
          )
          ..listen(pairingDue, (_) => steps.add("pair"))
          ..listen(homeDirectoryDue, (_) => steps.add("directory"))
          ..listen(shippingDue, (_) => steps.add("logs"))
          ..read(active)
          ..read(wakeChain);
    activeSet(scope, true);
    return (scope: scope, steps: steps);
  }

  for (final (name, fire) in [
    ("a wake", (Scope scope) => deviceWoke(scope)),
    (
      "a network change",
      (Scope scope) => networkChanged(scope, const IListConst(["10.0.0.2"])),
    ),
    ("the tunnel starting", (Scope scope) => tunnelStarted(scope)),
  ]) {
    test("$name rejoins, pairs, reopens the directory, ships logs", () async {
      final (:scope, :steps) = chain();
      addTearDown(scope.dispose);
      fire(scope);
      await pumpEventQueue();
      expect(steps, ["rejoin", "pair", "directory", "logs"]);
    });
  }

  test("nothing runs while island is off", () async {
    final (:scope, :steps) = chain();
    addTearDown(scope.dispose);
    activeSet(scope, false);
    await pumpEventQueue();
    deviceWoke(scope);
    await pumpEventQueue();
    expect(steps, isEmpty);
  });

  testWidgets("a burst of lines is shipped once, a moment after the last", (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final scope = Scope();
    addTearDown(scope.dispose);
    var due = 0;
    scope
      ..listen(shippingDue, (_) => due++)
      ..read(active)
      ..read(logShipping);
    for (var line = 0; line < 5; line++) {
      logWritten(scope);
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(due, 0);
    await tester.pump(Shipped.burstFor - const Duration(milliseconds: 500));
    expect(due, 1);
    await tester.pump(const Duration(minutes: 5));
    expect(due, 1);
  });

  test("the tunnel's pushes are read, anything else is dropped", () {
    expect(
      [
        {"event": "state", "state": "connected"},
        {"event": "link", "key": "home", "handshake": 1795700000000},
        {"event": "wake"},
        {"event": "log", "line": "a line"},
        {"event": "state", "state": "sideways"},
        {"event": "link", "key": "home"},
        "wake",
      ].map(TunnelEvent.decoded),
      [
        const TunnelStateChanged(TunnelState.connected),
        const LinkChanged("home", 1795700000000),
        const DeviceWoke(),
        const LogWritten("a line"),
        null,
        null,
        null,
      ],
    );
  });
}
