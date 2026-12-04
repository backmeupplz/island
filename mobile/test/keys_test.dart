import "dart:convert";
import "dart:typed_data";

import "package:flutter_test/flutter_test.dart";
import "package:island/island/model/keys.dart";
import "package:island/lock/model/roster_check.dart";

void main() {
  final shared = Uint8List.fromList(List.generate(32, (at) => at));
  final plain = utf8.encode(
    "island sealed enrolment test, longer than one block of thirty-two bytes",
  );

  test("sealing matches the edge's", () {
    final sealed = shared.sealed("island/v1 enrol request", plain);
    expect(
      base64Encode(sealed),
      "S+8GoAL0CseGAUqPxt/lcdrziKelFQMMTee01rGX/wJr681J1ceEPa8mXByR88FM9/F3FZBmuYLkxNWZfWe/5LmhuT9eWhH7gAuGBZxFOO3k2Fljgn/Z",
    );
    expect(shared.opened("island/v1 enrol request", sealed), plain);
    expect(shared.opened("island/v1 enrol reply", sealed), isNull);
    expect(
      shared.opened(
        "island/v1 enrol request",
        sealed.map((byte) => (byte + 1) & 0xff).toList(),
      ),
      isNull,
    );
    expect(
      shared.opened("island/v1 enrol request", sealed.sublist(0, 15)),
      isNull,
    );
    final empty = shared.sealed("island/v1 enrol request", const []);
    expect(base64Encode(empty), "cWrYyMeyV69xzsL00HWroQ==");
    expect(shared.opened("island/v1 enrol request", empty), isEmpty);
  });

  test("an offer's proof matches the hub's", () {
    expect(
      "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8="
          .pairMac(
            PairProof.offerBytes("from", "to", utf8.encode("kem"), 1795700000),
          )
          .map((byte) => byte.toRadixString(16).padLeft(2, "0"))
          .join(),
      "e2b693216970bb378344ba9c8fe9ad43574a4a2685a78e2b07d74f9637a43b64",
    );
    expect(
      "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8="
          .pairMac(
            PairProof.answerBytes(
              "from",
              "to",
              utf8.encode("kem"),
              utf8.encode("ct"),
            ),
          )
          .map((byte) => byte.toRadixString(16).padLeft(2, "0"))
          .join(),
      "57e3f5a17aa33ad966650e0a1fe07350dd7e83e90f9da5b699cd43f435be0132",
    );
  });

  test("the identity proof key matches the hub's", () {
    final shared = base64Decode("Sl2dW6TOLeFyjjv0gDUPJeB+IclH0Z4zdvCbPB4WF0I=");
    const alice = "hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo=";
    const bob = "3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=";
    expect(
      shared.identityProofKey(alice, bob),
      "a7p2cLseeF2yG2B2aXXOC1RbPtHpmQJhS5xUYq1nyO4=",
    );
    expect(
      shared.identityProofKey(bob, alice),
      shared.identityProofKey(alice, bob),
    );
    expect(
      () => Uint8List(32).identityProofKey(alice, bob),
      throwsFormatException,
    );
  });

  test("names become the hub's labels", () {
    expect("My Laptop".label, "my-laptop");
    expect("--Phone 9a--".label, "phone-9a");
    expect("🏝".label, isNull);
    expect("Laptop".label, "laptop".label);
  });

  test("a call's tag matches the edge's", () {
    expect(
      "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8=".callValue(
        "/island.v1.Island/Members",
        1795700000,
      ),
      "1795700000."
      "ff2549aae834b1959966cb3c6ac513bd9f1fc0eb563c4c549d24e6c733280805",
    );
  });
}
