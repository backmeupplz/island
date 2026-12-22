import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_secure_storage/flutter_secure_storage.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/keeper.dart";
import "package:island/island/model/applied.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/following.dart";
import "package:island_tunnel/island_tunnel.dart";

const _plan = Plan(
  privateKey: "private=",
  address: "10.20.0.5",
  prefix: 24,
  dns: "10.20.0.1",
  hub: Side(
    publicKey: "hub=",
    presharedKey: "",
    allowedIps: IListConst(["10.20.0.0/24"]),
  ),
  edge: Side(
    publicKey: "edge=",
    presharedKey: "",
    allowedIps: IListConst(["10.20.0.3/32"]),
  ),
);

/// iOS's tunnel: its extension follows home, and the app starts it and shows
/// what it says.
void main() {
  late _Extension extension;

  setUp(() {
    IslandTunnel.platform = extension = _Extension();
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() => extension.close());

  Future<Scope> followed(WidgetTester tester) async {
    final scope = Scope(
      overrides: {
        MappingStoreOverride(
          from: plan,
          to: Store<Plan?>.accum((_) => _plan, debugLabel: "testPlan"),
        ),
      },
    );
    addTearDown(scope.dispose);
    scope.read(following);
    followAsked(scope);
    await tester.pump();
    await tester.pump();
    return scope;
  }

  testWidgets("the app shows the status the extension says", (tester) async {
    final scope = await followed(tester);
    expect(extension.steps, ["follow"]);
    expect((scope.read(following) as StatusRunning).address, "10.20.0.5");
    extension.push(const StatusChanged('{"address":"10.20.0.6","fellows":[]}'));
    await tester.pump();
    expect((scope.read(following) as StatusRunning).address, "10.20.0.6");
    expect(extension.applied, isEmpty);
    followStopped(scope);
    await tester.pump();
    extension.push(const StatusChanged('{"address":"10.20.0.7","fellows":[]}'));
    await tester.pump();
    expect(scope.read(following), const Status.stopped());
  });

  testWidgets("an extension that stopped is started again at once, one that "
      "does not come up once by the backstop, then on an event", (
    tester,
  ) async {
    final scope = await followed(tester);
    extension
      .._starts = false
      ..show(TunnelState.disconnected);
    await tester.pump();
    await tester.pump();
    expect(extension.steps, ["follow", "follow"]);
    await tester.pump();
    final down = scope.read(following) as StatusRunning;
    expect((down.failure, down.attempt, down.starting), ("no route", 1, false));
    expect(down.retryAt, isNot(0));
    await tester.pump(Applied.retryBackstop);
    expect(extension.steps, hasLength(3));
    await tester.pump(const Duration(hours: 1));
    expect(extension.steps, hasLength(3));
    extension
      .._starts = true
      ..push(const DeviceWoke());
    await tester.pump();
    await tester.pump();
    expect(extension.steps, hasLength(4));
    expect(scope.read(system), TunnelState.connected);
    await tester.pump(const Duration(hours: 1));
    expect(extension.steps, hasLength(4));
  });

  testWidgets("a first start that fails shows why, and a network change "
      "starts it again", (tester) async {
    extension._starts = false;
    final scope = await followed(tester);
    await tester.pump();
    expect((scope.read(following) as StatusRunning).failure, "no route");
    extension._sites.add(["10.20.0.5 utun4#0"]);
    await tester.pump();
    final started = extension.steps.length;
    extension._sites.add([]);
    await tester.pump();
    expect(extension.steps, hasLength(started));
    extension
      .._starts = true
      .._sites.add(["192.168.1.40 en0#1"]);
    await tester.pump();
    await tester.pump();
    expect(extension.steps, ["follow", "follow"]);
    final up = scope.read(following) as StatusRunning;
    expect((up.failure, up.address), (null, "10.20.0.5"));
    followStopped(scope);
    await tester.pump();
  });

  testWidgets("what the extension keeps the app reads again, and what the "
      "app keeps the extension does", (tester) async {
    final scope = await followed(tester);
    scope.read(trusted);
    await tester.pump();
    expect(scope.read(trusted), isNull);
    await const Keeper().keepRoster(
      SignedRoster(roster: Roster().writeToBuffer()),
    );
    expect(extension.steps, ["follow", "reload"]);
    extension.push(const EntryKept(Keeper.rosterEntry));
    await tester.pump();
    await tester.pump();
    expect(scope.read(trusted), isNotNull);
  });
}

final class _Extension
    implements
        TunnelPlatform,
        TunnelSystem,
        TunnelEvents,
        TunnelNetwork,
        TunnelFollowing {
  final steps = <String>[];
  final applied = <String>[];
  final _sites = StreamController<List<String>>.broadcast();
  final _events = StreamController<TunnelEvent>.broadcast();
  var _shown = TunnelState.disconnected;
  var _wanted = true;
  var _starts = true;

  Future<void> close() async {
    await _sites.close();
    await _events.close();
  }

  void push(TunnelEvent event) => _events.add(event);

  void show(TunnelState state) {
    _shown = state;
    push(TunnelStateChanged(state));
  }

  @override
  Future<bool> follow() async {
    steps.add("follow");
    show(TunnelState.connecting);
    show(_starts ? TunnelState.connected : TunnelState.disconnected);
    return true;
  }

  @override
  Future<void> reload() async => steps.add("reload");

  @override
  Future<String?> status() async => '{"address":"10.20.0.5","fellows":[]}';

  @override
  Future<bool> pushes() async => true;

  @override
  Stream<TunnelEvent> events() => _events.stream;

  @override
  Stream<List<String>> networkChanges() => _sites.stream;

  @override
  Future<TunnelState?> state() async => _shown;

  @override
  Future<bool> prepare() async => true;

  @override
  Future<bool> wanted() async => _wanted;

  @override
  Future<void> setWanted({required bool on}) async => _wanted = on;

  @override
  Future<void> down() async => show(TunnelState.disconnected);

  @override
  Future<bool> applyChosen(String config, {String? edge}) async {
    applied.add(config);
    return true;
  }

  @override
  Future<Map<String, int>> handshakes() async => const {};

  @override
  Future<String?> running() async => null;

  @override
  Future<String> readLog() async => "";

  @override
  Future<String?> lastError() async => "no route";

  @override
  Future<void> log(String category, String message, {bool error = false}) =>
      Future.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
