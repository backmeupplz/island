import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter/services.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/app/theme.dart";
import "package:island/island/keeper.dart";
import "package:island/island/model/exit.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/following.dart";
import "package:island/island/widget/internet.dart";
import "package:island_tunnel/island_tunnel.dart";
import "package:material_ui/material_ui.dart";

const _hub = "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=";
const _edge = "mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8=";
const _house = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw=";
const _psk = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=";

const _own = OfferedExit(address: "10.20.0.1", name: "home");
const _machine = OfferedExit(
  address: "10.20.0.5",
  name: "house",
  resolver: "192.168.7.22",
  throughHome: true,
);

const _fellow = Fellow(
  name: "house",
  address: "10.20.0.5",
  publicKey: _house,
  presharedKey: _psk,
  endpoint: "198.51.100.8:40000",
  machine: true,
);

Plan _plan(
  OfferedExit offered, {
  bool lan = false,
  bool direct = false,
  List<OfferedExit>? exits,
}) => Plan(
  privateKey: "private=",
  address: "10.20.0.20",
  prefix: 24,
  dns: "10.20.0.1",
  hub: const Side(
    publicKey: _hub,
    presharedKey: _psk,
    allowedIps: IListConst(["10.20.0.0/24"]),
    endpoint: "198.51.100.2:51820",
  ),
  edge: const Side(
    publicKey: _edge,
    presharedKey: _psk,
    allowedIps: IListConst(["10.20.0.3/32"]),
    endpoint: "edge.example.org:51820",
  ),
  neighbours: const IListConst([_fellow]),
  listed: const ISetConst({_house}),
  listedFresh: true,
  hubFresh: true,
  homeHeard: {_house: DateTime.now().millisecondsSinceEpoch}.lock,
  machineKeys: const IMapConst({"10.20.0.5": _house}),
  direct: direct ? const ISetConst({_house}) : const ISetConst({}),
  exits: exits?.lock,
  exit: ChosenExit(
    offered: offered,
    lan: lan,
    edge: const IListConst(["203.0.113.3"]),
  ),
);

/// What a peer of the configuration carries.
List<String> _carried(Plan plan, String key) => [
  for (final peer in plan.config.split("[Peer]").skip(1))
    if (peer.contains("PublicKey = $key"))
      for (final line in peer.split("\n"))
        if (line.startsWith("AllowedIPs = "))
          ...line.substring("AllowedIPs = ".length).split(", "),
];

bool _routed(Plan plan, String key, String address) =>
    _carried(plan, key).any((net) => ChosenExit.holds(net, address));

void main() {
  test("home carries the internet, all of it but the edge's address", () {
    final plan = _plan(_own);
    expect(plan.config, contains("# Exit = $_hub, $_hub\n"));
    expect(plan.config, contains("DNS = 10.20.0.1"));
    expect(plan.config, contains("Endpoint = 203.0.113.3:51820"));
    expect(plan.config, isNot(contains("edge.example.org")));
    for (final address in [
      "8.8.8.8",
      "203.0.113.2",
      "203.0.113.4",
      "192.168.1.1",
      "2001:db8::1",
    ]) {
      expect(_routed(plan, _hub, address), isTrue, reason: address);
    }
    expect(_routed(plan, _hub, "203.0.113.3"), isFalse);
    expect(plan.exitTrouble, isNull);
  });

  test("an exit on a direct link carries it itself, home once it is gone", () {
    final plan = _plan(_machine, direct: true);
    expect(plan.config, contains("# Exit = $_house, $_hub\n"));
    expect(plan.config, contains("DNS = 192.168.7.22"));
    expect(_routed(plan, _house, "8.8.8.8"), isTrue);
    expect(_carried(plan, _hub), ["10.20.0.0/24"]);
    expect(_plan(_machine).config, contains("# Exit = $_hub, $_hub\n"));
  });

  test("an exit nobody carries goes nowhere, never around the tunnel", () {
    final alone = _plan(_machine.copyWith(throughHome: false));
    final dropped = _plan(_machine, exits: const [_own]);
    final edge = _plan(_own.copyWith(address: "10.20.0.3"));
    for (final plan in [alone, dropped, edge.copyWith(exits: IList())]) {
      expect(
        plan.config,
        contains("# Exit = ${ChosenExit.nowhere}, ${ChosenExit.nowhere}\n"),
      );
      expect(_routed(plan, ChosenExit.nowhere, "8.8.8.8"), isTrue);
      expect(_routed(plan, ChosenExit.nowhere, "2001:db8::1"), isTrue);
      expect(_carried(plan, _hub), ["10.20.0.0/24"]);
      expect(plan.exitTrouble, isNotNull);
    }
  });

  test("the local network stays reachable when asked, not its resolver", () {
    final plan = _plan(_machine, lan: true);
    for (final address in ["192.168.1.1", "10.1.2.3", "fe80::1"]) {
      expect(_routed(plan, _hub, address), isFalse, reason: address);
    }
    for (final address in ["192.168.7.22", "8.8.8.8", "100.64.0.1"]) {
      expect(_routed(plan, _hub, address), isTrue, reason: address);
    }
  });

  test("home's silence and the exit's are told apart", () {
    final plan = _plan(_machine, exits: const [_machine]);
    expect(plan.exitTrouble, isNull);
    expect(
      plan.copyWith(hubFresh: false).exitTrouble,
      startsWith("home does not answer."),
    );
    expect(
      plan.copyWith(homeHeard: const IMapConst({})).exitTrouble,
      startsWith("house does not answer home."),
    );
    // A limited member has no machine among its neighbours.
    expect(plan.copyWith(neighbours: const IListConst([])).exitTrouble, isNull);
    final named = _plan(
      _machine.copyWith(resolver: ""),
      direct: true,
    ).copyWith(hubFresh: false);
    expect(named.exitTrouble, startsWith("house asks home for names"));
  });

  test("until the edge's address is known nothing asks for its name", () {
    final plan = _plan(_own);
    final unknown = plan.copyWith(
      exit: plan.exit?.copyWith(edge: const IListConst([])),
    );
    expect(unknown.config, isNot(contains("edge.example.org")));
    expect(_routed(unknown, _hub, "203.0.113.3"), isTrue);
  });

  test("without an exit nothing outside the island is carried", () {
    final plan = _plan(_own).copyWith(exit: null);
    expect(plan.config, isNot(contains("Exit")));
    expect(_carried(plan, _hub), ["10.20.0.0/24"]);
    expect(plan.config, contains("Endpoint = edge.example.org:51820"));
  });

  test("the choice is kept, and forgotten with the island", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final kept = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel("plugins.it_nomads.com/flutter_secure_storage"),
          (call) async {
            final key = (call.arguments as Map)["key"] as String?;
            switch (call.method) {
              case "write":
                kept[key!] = (call.arguments as Map)["value"] as String;
              case "delete":
                kept.remove(key);
              case "read":
                return kept[key];
            }
            return null;
          },
        );
    final exit = _plan(_machine, lan: true).exit;
    await const Keeper().keepExit(exit);
    expect(await const Keeper().exit(), exit);
    // What is learned of another exit meanwhile changes nothing of the choice.
    await const Keeper().learnExit(const ChosenExit(offered: _own));
    expect(await const Keeper().exit(), exit);
    final learned = exit!.copyWith(edge: const IListConst(["203.0.113.9"]));
    await const Keeper().learnExit(learned.copyWith(lan: false));
    expect(await const Keeper().exit(), learned);
    await const Keeper().forget();
    expect(await const Keeper().exit(), isNull);
  });

  Future<void> shown(WidgetTester tester, TunnelState state) async {
    final scope = Scope(
      overrides: {
        MappingStoreOverride(
          from: system,
          to: Store<TunnelState?>.accum((_) => state, debugLabel: "fixed"),
        ),
        MappingStoreOverride(
          from: following,
          to: Store<Status>.accum(
            (_) => Status.fromMessage(
              _plan(
                _machine.copyWith(throughHome: false),
                exits: [_own, _machine.copyWith(throughHome: false)],
              ).message(),
            ),
            debugLabel: "fixed",
          ),
        ),
      },
    );
    await tester.pumpWidget(
      Caffeine(
        scopeFactory: (_) => scope,
        child: MaterialApp(
          theme: lightTheme,
          home: const Scaffold(body: SingleChildScrollView(child: Internet())),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets("the app says plainly when there is no internet", (tester) async {
    await shown(tester, TunnelState.connected);
    expect(find.text("The network this device is on"), findsOneWidget);
    expect(find.text("home"), findsOneWidget);
    expect(find.text("house"), findsOneWidget);
    expect(find.textContaining("No internet: house is reached"), findsOne);
    expect(find.byType(SwitchListTile), findsOne);
  });

  testWidgets("a tunnel that is down carries no exit", (tester) async {
    await shown(tester, TunnelState.disconnected);
    expect(find.textContaining("house is reached"), findsNothing);
    expect(find.textContaining("he tunnel is down"), findsOne);
  });
}
