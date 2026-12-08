import "package:caffeine/caffeine.dart";
import "package:collection/collection.dart";
import "package:fixnum/fixnum.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/held.dart";
import "package:island/lock/model/roster_check.dart";

extension IslandCalls on StoreAcc<Object?> {
  Future<T> island<T>(Future<T> Function(IslandClient client) call) async {
    final at = read(deployment) ?? await const Edge().deployment();
    if (at == null) {
      throw const FormatException("this device does not know its island");
    }
    final kept = read(held);
    if (kept is! HeldMember) {
      throw const FormatException("this device is not on the island");
    }
    return Edge.calling(at, kept.edgeBase, call);
  }

  Future<SignedRoster?> homeRoster(Deployment at) async {
    await syncWithHome(this, at);
    final homeHolds = await Edge.current(at);
    final start = read(trusted)?.signed;
    if (homeHolds == null) {
      return start;
    }
    return walked(
      from: start,
      to: homeHolds,
      history: (after) => Edge.history(at, after),
      verifies: (signed, current) async =>
          await signed.verified(
            current: current,
            deployment: at,
            tunnel: read(tunnel),
          ) !=
          null,
    );
  }

  static Future<SignedRoster> walked({
    required SignedRoster? from,
    required SignedRoster to,
    required Future<List<SignedRoster>> Function(Int64 after) history,
    required Future<bool> Function(SignedRoster signed, SignedRoster? current)
    verifies,
  }) async {
    bool reached(SignedRoster? held) =>
        held != null &&
        const ListEquality<int>().equals(held.roster, to.roster);
    if (from != null && reached(from)) {
      return from;
    }
    final batch = await history(
      from == null ? Int64.ZERO : Roster.fromBuffer(from.roster).version,
    );
    if (batch.isEmpty) {
      throw const FormatException(
        "home and this device hold different rosters; try again in a minute",
      );
    }
    final held = await batch.fold<Future<SignedRoster?>>(Future.value(from), (
      previous,
      signed,
    ) async {
      final before = await previous;
      if (reached(before)) {
        return before;
      }
      if (!await verifies(signed, before)) {
        throw const FormatException(
          "home holds a roster this device cannot verify",
        );
      }
      return signed;
    });
    return walked(from: held, to: to, history: history, verifies: verifies);
  }
}
