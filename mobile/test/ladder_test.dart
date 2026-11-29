import "dart:convert";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/directory.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/facts.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/status.dart";

void main() {
  const psk = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=";
  const serverKey = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw=";
  const plan = Plan(
    privateKey: "private=",
    address: "10.66.0.22",
    prefix: 24,
    dns: "10.66.0.1",
    hub: Side(
      publicKey: "hub=",
      presharedKey: psk,
      allowedIps: IListConst(["10.66.0.0/24"]),
    ),
    edge: Side(
      publicKey: "edge=",
      presharedKey: psk,
      allowedIps: IListConst(["10.66.0.3/32"]),
    ),
  );
  const server = MachinePin(
    name: "server",
    address: "10.66.0.2",
    publicKey: serverKey,
  );

  Located seen({Map<String, List<String>>? candidates}) => (
    endpoints: {serverKey: "192.168.1.1:40000"},
    hub: null,
    candidates: candidates,
    homeHeard: null,
    rosterVersion: Int64(1),
    rosterDigest: const <int>[],
    at: DateTime.now(),
  );

  test("the ladder tries the shared LAN first, then the public endpoint", () {
    expect(
      Ladder.of(
        ["192.168.1.40", "172.17.0.1"],
        "192.168.1.1:40000",
        ["172.17.0.1:51841", "10.9.9.9:51841", "192.168.1.20:51841"],
      ),
      const Ladder(
        tries: IListConst([
          "192.168.1.20:51841",
          "192.168.1.1:40000",
          "10.9.9.9:51841",
        ]),
        rest: "192.168.1.1:40000",
      ),
    );
    expect(Ladder.of(const [], null, const []), isNull);
  });

  test("only local candidates outside the island are taken", () {
    expect(
      Ladder.accepted("10.66.0.0/24", [
        "192.168.1.20:51820",
        "10.66.0.2:51820",
        "203.0.113.4:51820",
        "[fd00::20]:51820",
        "[fe80::1]:51820",
        "192.168.1.20:0",
      ]),
      const IListConst(["192.168.1.20:51820", "[fd00::20]:51820"]),
    );
  });

  test(
    "a trial moves on every ten seconds, rests, and holds once answered",
    () {
      final start = DateTime(2026, 11, 28, 12);
      const ladder = Ladder(tries: IListConst(["a:1", "b:1"]), rest: "b:1");
      final first = Trial.step(start, 0, ladder, null)!;
      expect(first.chosen, "a:1");
      final second = Trial.step(start.add(Trial.tryFor), 0, ladder, first)!;
      expect(second.chosen, "b:1");
      final resting = Trial.step(
        start.add(Trial.tryFor * 2),
        0,
        ladder,
        second,
      )!;
      expect(resting.index, 2);
      expect(resting.chosen, "b:1");
      expect(
        Trial.step(
          start.add(Trial.tryFor * 2 + Trial.restFor),
          0,
          ladder,
          resting,
        )!.chosen,
        "a:1",
      );
      final answered = start.add(Trial.tryFor * 3).millisecondsSinceEpoch;
      expect(
        Trial.step(start.add(Trial.tryFor * 4), answered, ladder, first),
        first,
      );
    },
  );

  test("a machine taking part becomes a neighbour reached on its LAN", () {
    final met = plan
        .sited(const IListConst(["192.168.1.40"]))
        .located(
          seen(
            candidates: {
              serverKey: ["192.168.1.20:41000"],
            },
          ),
          machines: [server],
          kept: {serverKey: psk},
        );
    expect(met.neighbours.single.machine, isTrue);
    final routed = met.routed(const {}, DateTime.now());
    expect(routed.config, contains("Endpoint = 192.168.1.20:41000"));
    expect(routed.config, contains("ListenPort = 51842"));
    final relayed = routed.located(seen(), machines: [server]);
    expect(
      relayed.neighbours.single.candidates,
      const IListConst(["192.168.1.20:41000"]),
    );
    expect(relayed.config, contains(serverKey));
  });

  test("rows say the route, the address and the last answer", () {
    final now = DateTime.now().millisecondsSinceEpoch;
    expect(
      FellowStatus(
        name: "phone",
        address: "10.66.0.21",
        publicKey: "phone=",
        direct: true,
        online: true,
        paired: true,
        endpoint: "192.168.1.23:51820",
        heard: now,
      ).facts(),
      ["Direct", "192.168.1.23:51820 (local)", "just now"],
    );
    expect(
      const FellowStatus(
        name: "server",
        address: "10.66.0.2",
        publicKey: "server=",
        direct: false,
        online: true,
        paired: true,
        endpoint: "192.168.1.20:41000",
      ).facts(),
      ["Via home", "direct to 192.168.1.20:41000 (local) not answering"],
    );
    expect(
      const FellowStatus(
        name: "laptop",
        address: "10.66.0.23",
        publicKey: "laptop=",
        direct: false,
        online: true,
        paired: true,
      ).facts(),
      ["Via home", "no address outside home"],
    );
  });

  test("a member behind home says when home last heard from it", () {
    final now = DateTime.now();
    const laptop = FellowStatus(
      name: "laptop",
      address: "10.66.0.23",
      publicKey: "laptop=",
      direct: false,
      online: true,
      paired: true,
    );
    expect(
      laptop.facts(
        now.subtract(const Duration(seconds: 20)).millisecondsSinceEpoch,
      ),
      ["Via home", "heard 20 s ago"],
    );
    expect(
      laptop
          .copyWith(endpoint: "198.51.100.7:51830")
          .facts(now.millisecondsSinceEpoch),
      [
        "Via home",
        "direct to 198.51.100.7:51830 not answering",
        "heard just now",
      ],
    );
    final gone = laptop.facts(
      now.subtract(const Duration(minutes: 4)).millisecondsSinceEpoch,
    );
    expect(gone, hasLength(1));
    expect(
      gone.single,
      matches(RegExp(r"^Offline since (\d+ [A-Z][a-z]{2}, )?\d\d:\d\d$")),
    );
    final status = Status.fromMessage({
      "address": "10.66.0.22",
      "fellows": <Object>[],
      "homeHeard": {"laptop=": 1800000000000},
    });
    expect((status as StatusRunning).homeHeard["laptop="], 1800000000000);
  });

  test("a saved status shows at once, judged by how old its handshake is", () {
    final saved = jsonEncode({
      "address": "10.66.0.22",
      "home": true,
      "seen": true,
      "hubHeard": DateTime.now()
          .subtract(const Duration(minutes: 10))
          .millisecondsSinceEpoch,
      "fellows": <Object>[],
    });
    final status = Status.saved(saved);
    expect(status, isA<StatusRunning>());
    expect((status as StatusRunning).home, isFalse);
    expect(status.seen, isTrue);
    expect(Status.saved("not json"), const Status.stopped());
  });
}
