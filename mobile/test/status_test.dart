import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/status.dart";

void main() {
  test("the status carries every peer's address, endpoint and handshake", () {
    final now = DateTime.now();
    const fellow = Fellow(
      name: "phone",
      address: "10.66.0.21",
      publicKey: "phone-key",
      presharedKey: "",
      endpoint: "198.51.100.9:51820",
    );
    final plan = const Plan(
      privateKey: "private",
      address: "10.66.0.22",
      prefix: 24,
      dns: "10.66.0.1",
      hub: Side(
        publicKey: "hub-key",
        presharedKey: "",
        allowedIps: IListConst(["10.66.0.0/24"]),
        endpoint: "203.0.113.4:51820",
      ),
      edge: Side(
        publicKey: "edge-key",
        presharedKey: "",
        allowedIps: IListConst(["10.66.0.3/32"]),
        endpoint: "192.0.2.7:51821",
      ),
      neighbours: IListConst([fellow]),
    ).routed({"hub-key": now.millisecondsSinceEpoch, "phone-key": 1}, now);
    final status = Status.fromMessage(
      plan.message(failure: "apply failed", pairing: "no answer from home"),
    );
    expect(status, isA<StatusRunning>());
    final running = status as StatusRunning;
    expect(running.address, "10.66.0.22");
    expect(running.hub, "203.0.113.4:51820");
    expect(running.edge, "192.0.2.7:51821");
    expect(running.home, isTrue);
    expect(running.hubHeard, now.millisecondsSinceEpoch);
    expect(running.failure, "apply failed");
    expect(running.pairing, "no answer from home");
    expect(running.fellows.single.endpoint, "198.51.100.9:51820");
    expect(running.fellows.single.heard, 1);
    expect(running.fellows.single.online, isFalse);
  });
}
