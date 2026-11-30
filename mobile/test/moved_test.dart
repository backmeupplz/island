import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/directory.dart";
import "package:island/follow/model/rotation.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/plan.dart";

void main() {
  const psk = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=";
  const serverKey = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw=";
  const laptopKey = "Wp2tYQ1x4cqH3l1Yh0JmTq0t9eYQ4m8n3V1x2aB7cDE=";
  const home = IListConst(["192.168.1.40"]);
  const away = IListConst(["10.120.7.3"]);
  final start = DateTime(2026, 11, 29, 12);

  Fellow fellow(String name, String key, String endpoint, String local) =>
      Fellow(
        name: name,
        address: name == "server" ? "10.66.0.2" : "10.66.0.23",
        publicKey: key,
        presharedKey: psk,
        endpoint: endpoint,
        candidates: IList([local]),
      );

  Plan planned(IList<String> own, Iterable<Fellow> fellows) => Plan(
    privateKey: "private=",
    address: "10.66.0.22",
    prefix: 24,
    dns: "10.66.0.1",
    hub: const Side(
      publicKey: "hub=",
      presharedKey: psk,
      allowedIps: IListConst(["10.66.0.0/24"]),
    ),
    edge: const Side(
      publicKey: "edge=",
      presharedKey: psk,
      allowedIps: IListConst(["10.66.0.3/32"]),
    ),
    neighbours: fellows.toIList(),
    listed: fellows.map((each) => each.publicKey).toISet(),
    listedFresh: true,
    locatedAt: start,
    locals: own,
  );

  Plan settled(Plan plan, Map<String, int> heard) => plan
      .routed(const {}, start)
      .routed(heard, start.add(const Duration(seconds: 5)));

  Fellow named(Plan plan, String key) =>
      plan.neighbours.firstWhere((each) => each.publicKey == key);

  final server = fellow(
    "server",
    serverKey,
    "203.0.113.7:51842",
    "192.168.1.20:51842",
  );
  final laptop = fellow(
    "laptop",
    laptopKey,
    "198.51.100.9:51843",
    "192.168.1.23:51843",
  );
  final heard = start.add(const Duration(seconds: 3)).millisecondsSinceEpoch;

  test("a direct link on a subnet that is gone goes through home at once", () {
    final before = settled(planned(home, [server]), {serverKey: heard});
    expect(named(before, serverKey).reach, "192.168.1.20:51842");
    expect(before.direct, contains(serverKey));
    final now = start.add(const Duration(seconds: 30));
    final moved = before.moved(home, away, now);
    expect(moved.plan.direct, isEmpty);
    expect(moved.plan.config, isNot(contains("AllowedIPs = 10.66.0.2/32")));
    expect(named(moved.plan, serverKey).reach, "203.0.113.7:51842");
    expect(moved.home, const IListConst(["server"]));
    expect(moved.said, "network changed: server goes through home");
    final stillOld = moved.plan.routed({
      serverKey: heard,
    }, now.add(const Duration(seconds: 5)));
    expect(stillOld.direct, isEmpty);
    expect(named(stillOld, serverKey).reach, "203.0.113.7:51842");
    final answered = stillOld.routed({
      serverKey: now.add(const Duration(seconds: 8)).millisecondsSinceEpoch,
    }, now.add(const Duration(seconds: 10)));
    expect(answered.direct, contains(serverKey));
    expect(named(answered, serverKey).reach, "203.0.113.7:51842");
  });

  test("links over the internet keep the silence rule", () {
    final before = settled(planned(away, [server]), {serverKey: heard});
    expect(named(before, serverKey).reach, "203.0.113.7:51842");
    final moved = before.moved(away, const IListConst(["10.44.0.8"]), start);
    expect(moved.plan.direct, before.direct);
    expect(moved.plan.neighbours, before.neighbours);
    expect(moved.said, "network changed: no direct link depended on it");
  });

  test("a subnet that stays on another interface moves nothing", () {
    final before = settled(planned(home, [server]), {serverKey: heard});
    final moved = before.moved(home, const IListConst(["192.168.1.41"]), start);
    expect(moved.plan.direct, before.direct);
    expect(named(moved.plan, serverKey).reach, "192.168.1.20:51842");
    expect(moved.home, isEmpty);
    expect(moved.back, isEmpty);
  });

  test("coming back onto a peer's subnet tries its local address at once", () {
    final before = settled(planned(away, [server, laptop]), {
      serverKey: heard,
      laptopKey: heard,
    });
    expect(named(before, serverKey).reach, "203.0.113.7:51842");
    final now = start.add(const Duration(seconds: 30));
    final moved = before.moved(away, home, now);
    expect(named(moved.plan, serverKey).reach, "192.168.1.20:51842");
    expect(named(moved.plan, laptopKey).reach, "192.168.1.23:51843");
    expect(moved.plan.direct, before.direct);
    expect(moved.back, const IListConst(["server", "laptop"]));
    expect(
      moved.said,
      "network changed: server and laptop try their local addresses again",
    );
    final routed = moved.plan.routed({
      serverKey: heard,
      laptopKey: heard,
    }, now.add(const Duration(seconds: 5)));
    expect(named(routed, serverKey).reach, "192.168.1.20:51842");
    expect(routed.config, contains("Endpoint = 192.168.1.20:51842"));
    expect(routed.direct, containsAll([serverKey, laptopKey]));
  });

  test("leaving and coming back counts the local link's handshake again", () {
    final before = settled(planned(home, [server, laptop]), {
      serverKey: heard,
      laptopKey: heard,
    });
    final left = before.moved(
      home,
      away,
      start.add(const Duration(seconds: 20)),
    );
    expect(left.said, "network changed: server and laptop go through home");
    final back = left.plan.moved(
      away,
      home,
      start.add(const Duration(seconds: 40)),
    );
    expect(back.back, const IListConst(["server", "laptop"]));
    final routed = back.plan.routed({
      serverKey: heard,
      laptopKey: heard,
    }, start.add(const Duration(seconds: 45)));
    expect(routed.direct, containsAll([serverKey, laptopKey]));
    expect(named(routed, laptopKey).reach, "192.168.1.23:51843");
  });

  test("a link already off its subnet is not moved twice", () {
    final before = settled(planned(home, [server]), {serverKey: heard});
    final once = before.moved(
      home,
      away,
      start.add(const Duration(seconds: 20)),
    );
    final twice = once.plan.moved(
      away,
      const IListConst(["10.120.7.4"]),
      start.add(const Duration(seconds: 25)),
    );
    expect(twice.home, isEmpty);
    expect(twice.plan.neighbours, once.plan.neighbours);
  });

  Located listed(
    DateTime at,
    Map<String, List<String>> candidates, [
    Map<String, String>? starts,
  ]) => (
    endpoints: {
      laptopKey: "198.51.100.9:51843",
      serverKey: "203.0.113.7:51842",
    },
    hub: null,
    candidates: candidates,
    starts: starts,
    hubCandidates: null,
    homeHeard: null,
    services: null,
    hubName: null,
    rosterVersion: Int64(1),
    rosterDigest: const <int>[],
    at: at,
  );

  test("a neighbour home lists on new networks goes through home at once", () {
    final before = settled(planned(home, [laptop]), {laptopKey: heard});
    expect(before.direct, contains(laptopKey));
    final now = start.add(const Duration(seconds: 30));
    final same = before.located(
      listed(now, {
        laptopKey: ["192.168.1.23:51843"],
      }),
    );
    expect(same.direct, contains(laptopKey));
    final shifted = before.located(
      listed(now, {
        laptopKey: ["10.120.7.9:51843"],
      }),
    );
    expect(shifted.direct, isEmpty);
    expect(shifted.config, isNot(contains("AllowedIPs = 10.66.0.23/32")));
    expect(named(shifted, laptopKey).trial?.index, 0);
    expect(named(shifted, laptopKey).reach, "198.51.100.9:51843");
    expect(
      shifted.routed({
        laptopKey: heard,
      }, now.add(const Duration(seconds: 5))).direct,
      isEmpty,
    );
    final answered = now.add(const Duration(seconds: 8));
    expect(
      shifted.routed({
        laptopKey: answered.millisecondsSinceEpoch,
      }, now.add(const Duration(seconds: 10))).direct,
      contains(laptopKey),
    );
    final relayed = before.located((
      endpoints: {laptopKey: "198.51.100.9:51843"},
      hub: null,
      candidates: null,
      starts: null,
      hubCandidates: null,
      homeHeard: null,
      services: null,
      hubName: null,
      rosterVersion: Int64(1),
      rosterDigest: const <int>[],
      at: now,
    ));
    expect(relayed.direct, contains(laptopKey));
  });

  test("a neighbour home lists as started again goes through home at once", () {
    final before = settled(planned(home, [laptop, server]), {
      laptopKey: heard,
      serverKey: heard,
    });
    expect(before.direct, hasLength(2));
    final now = start.add(const Duration(seconds: 30));
    final local = {
      laptopKey: ["192.168.1.23:51843"],
      serverKey: ["192.168.1.20:51842"],
    };
    final first = before.located(
      listed(now, local, {laptopKey: "b25l", serverKey: "dHdv"}),
    );
    expect(first.direct, hasLength(2));
    final same = first.located(
      listed(now, local, {laptopKey: "b25l", serverKey: "dHdv"}),
    );
    expect(same.direct, hasLength(2));
    expect(
      same.located(listed(now, local, {laptopKey: ""})).direct,
      hasLength(2),
    );
    final again = same.located(
      listed(now, local, {laptopKey: "dGhyZWU=", serverKey: "dHdv"}),
    );
    expect(again.direct.unlock, {serverKey});
    expect(again.config, isNot(contains("AllowedIPs = 10.66.0.23/32")));
    expect(named(again, laptopKey).trial?.index, 0);
    expect(
      again
          .routed({
            laptopKey: heard,
            serverKey: heard,
          }, now.add(const Duration(seconds: 5)))
          .direct
          .unlock,
      {serverKey},
    );
    final answered = now.add(const Duration(seconds: 8));
    expect(
      again.routed({
        laptopKey: answered.millisecondsSinceEpoch,
        serverKey: heard,
      }, now.add(const Duration(seconds: 10))).direct,
      containsAll([laptopKey, serverKey]),
    );
    expect(
      before.located(listed(now, local, {laptopKey: "dGhyZWU="})).direct,
      hasLength(2),
    );
  });

  test("a failed pairing is tried again soon, waiting longer each time", () {
    expect(
      [for (var failed = 1; failed <= 7; failed++) Rotation.retryAfter(failed)],
      [
        for (final seconds in [5, 10, 20, 40, 60, 60, 60])
          Duration(seconds: seconds),
      ],
    );
  });

  test("the same subnet on another network is a move too", () {
    const wifi = IListConst(["192.168.1.40 wlan0#1"]);
    const elsewhere = IListConst(["192.168.1.40 wlan0#2"]);
    final before = settled(planned(wifi, [server]), {serverKey: heard});
    expect(before.direct, contains(serverKey));
    final now = start.add(const Duration(seconds: 30));
    final renewed = before.moved(wifi, wifi, now);
    expect(renewed.plan.direct, contains(serverKey));
    final moved = before.moved(wifi, elsewhere, now);
    expect(moved.plan.direct, isEmpty);
    expect(moved.home, const IListConst(["server"]));
    expect(named(moved.plan, serverKey).reach, "192.168.1.20:51842");
    final returned = settled(
      planned(elsewhere, [server]),
      {},
    ).moved(elsewhere, wifi, now);
    expect(returned.back, isEmpty);
    final far = settled(planned(away, [server]), {});
    expect(far.moved(away, wifi, now).back, const IListConst(["server"]));
  });

  test("home is reached on its own network and left at once", () {
    const wifi = IListConst(["192.168.1.40 wlan0#1"]);
    const homeKey = "hub=";
    final base = planned(
      wifi,
      const [],
    ).movedHub("203.0.113.1:51820").sited(wifi, start);
    Located fromHome(DateTime at) => (
      endpoints: const {},
      hub: null,
      candidates: const {},
      starts: null,
      hubCandidates: const ["172.17.0.1:51820", "192.168.1.2:51820"],
      homeHeard: null,
      services: null,
      hubName: null,
      rosterVersion: Int64(1),
      rosterDigest: const <int>[],
      at: at,
    );
    final local = base.located(fromHome(start));
    expect(local.hubReach, "192.168.1.2:51820");
    expect(local.config, contains("Endpoint = 192.168.1.2:51820"));
    final answered = local.routed({
      homeKey: start.add(const Duration(seconds: 1)).millisecondsSinceEpoch,
    }, start.add(const Duration(seconds: 30)));
    expect(answered.hubReach, "192.168.1.2:51820");
    final left = answered.moved(
      wifi,
      away,
      start.add(const Duration(minutes: 1)),
    );
    expect(left.plan.hubReach, "203.0.113.1:51820");
    expect(left.plan.config, contains("Endpoint = 203.0.113.1:51820"));
    final renewed = answered.moved(
      wifi,
      const IListConst(["192.168.1.40 wlan0#1", "fd00::40 wlan0#1"]),
      start.add(const Duration(seconds: 40)),
    );
    expect(renewed.plan.hubReach, "192.168.1.2:51820");
    expect(renewed.plan.hubSince, answered.hubSince);
    final back = left.plan.moved(
      away,
      wifi,
      start.add(const Duration(minutes: 2)),
    );
    expect(back.plan.hubReach, "192.168.1.2:51820");
    final silent = local.routed(
      const {},
      start.add(const Duration(seconds: 11)),
    );
    expect(silent.hubReach, "203.0.113.1:51820");
    expect(silent.hubGaveUp, isTrue);
    expect(
      silent.located(fromHome(start.add(const Duration(seconds: 30)))).hubReach,
      "203.0.113.1:51820",
    );
    expect(
      silent.sited(wifi, start.add(const Duration(seconds: 40))).hubReach,
      "203.0.113.1:51820",
    );
    final stale = answered.routed({
      homeKey: start.add(const Duration(seconds: 1)).millisecondsSinceEpoch,
    }, start.add(const Duration(minutes: 3)));
    expect(stale.hubReach, "203.0.113.1:51820");
    final elsewhere = local.moved(
      wifi,
      const IListConst(["10.0.0.5 wlan0#2"]),
      start.add(const Duration(seconds: 5)),
    );
    expect(elsewhere.plan.hubReach, "203.0.113.1:51820");
  });

  test("a neighbour home sees at a new address goes through home at once", () {
    final before = settled(planned(home, [laptop]), {laptopKey: heard});
    expect(before.direct, contains(laptopKey));
    final now = start.add(const Duration(seconds: 30));
    Located seen(String endpoint) => (
      endpoints: {laptopKey: endpoint},
      hub: null,
      candidates: null,
      starts: null,
      hubCandidates: null,
      homeHeard: null,
      services: null,
      hubName: null,
      rosterVersion: Int64(1),
      rosterDigest: const <int>[],
      at: now,
    );
    expect(
      before.located(seen("198.51.100.9:40000")).direct,
      contains(laptopKey),
    );
    final roamed = before.located(seen("203.0.113.44:51843"));
    expect(roamed.direct, isEmpty);
    expect(named(roamed, laptopKey).reach, "192.168.1.23:51843");
    expect(
      roamed.routed({
        laptopKey: heard,
      }, now.add(const Duration(seconds: 5))).direct,
      isEmpty,
    );
  });

  test(
    "home seeing a neighbour at a private address it did not report is no move",
    () {
      final before = settled(planned(home, [laptop]), {laptopKey: heard});
      final now = start.add(const Duration(seconds: 30));
      Located seen(String endpoint) => (
        endpoints: {laptopKey: endpoint},
        hub: null,
        candidates: {
          laptopKey: ["192.168.1.23:51843"],
        },
        starts: null,
        hubCandidates: null,
        homeHeard: null,
        services: null,
        hubName: null,
        rosterVersion: Int64(1),
        rosterDigest: const <int>[],
        at: now,
      );
      final hairpin = before.located(seen("192.168.1.1:51843"));
      expect(hairpin.direct, contains(laptopKey));
      final own = hairpin.located(seen("192.168.1.23:51843"));
      expect(own.direct, contains(laptopKey));
      expect(
        own.located(seen("192.168.1.1:51843")).direct,
        contains(laptopKey),
      );
      expect(Ladder.roamed("192.168.1.1:1", "192.168.1.23:1"), isFalse);
      expect(Ladder.roamed("192.168.1.1:1", "198.51.100.9:1"), isFalse);
      expect(Ladder.roamed("203.0.113.4:1", "198.51.100.9:1"), isTrue);
    },
  );

  test("this device listed on another network drops every direct link", () {
    const self = "self=";
    final before = settled(planned(home, [laptop, server]), {
      laptopKey: heard,
      serverKey: heard,
    });
    expect(before.direct, hasLength(2));
    final now = start.add(const Duration(seconds: 30));
    Located seen(List<String> mine) => (
      endpoints: {laptopKey: "198.51.100.9:51843", self: "203.0.113.70:51842"},
      hub: null,
      candidates: {
        laptopKey: ["192.168.1.23:51843"],
        serverKey: ["192.168.1.20:51842"],
        self: mine,
      },
      starts: null,
      hubCandidates: null,
      homeHeard: null,
      services: null,
      hubName: null,
      rosterVersion: Int64(1),
      rosterDigest: const <int>[],
      at: now,
    );
    final first = before.located(seen(["192.168.1.40:51842"]), own: self);
    expect(first.direct, hasLength(2));
    final again = first.located(seen(["192.168.1.40:51842"]), own: self);
    expect(again.direct, hasLength(2));
    final away = again.located(seen(["10.120.7.3:51842"]), own: self);
    expect(away.direct, isEmpty);
    expect(
      away.routed({
        laptopKey: heard,
      }, now.add(const Duration(seconds: 5))).direct,
      isEmpty,
    );
  });

  test("a failed pairing while direct sends the next one through home", () {
    final before = settled(planned(home, [server]), {serverKey: heard});
    expect(before.direct, contains(serverKey));
    final now = start.add(const Duration(seconds: 30));
    final after = before.unconfirmed(serverKey, now);
    expect(after.direct, isEmpty);
    expect(after.config, isNot(contains("AllowedIPs = 10.66.0.2/32")));
    expect(
      after.routed({
        serverKey: heard,
      }, now.add(const Duration(seconds: 5))).direct,
      isEmpty,
    );
    expect(after.unconfirmed(serverKey, now), after);
  });
}
