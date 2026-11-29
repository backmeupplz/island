import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_test/flutter_test.dart";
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
}
