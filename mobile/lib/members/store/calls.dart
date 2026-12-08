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
    bool same(SignedRoster? held) =>
        held != null &&
        homeHolds != null &&
        const ListEquality<int>().equals(held.roster, homeHolds.roster);
    final start = read(trusted)?.signed;
    if (homeHolds == null || same(start)) {
      return start;
    }
    final walked = await _walked(at, start, same);
    if (!same(walked)) {
      throw const FormatException(
        "home and this device hold different rosters; try again in a minute",
      );
    }
    return walked;
  }

  Future<SignedRoster?> _walked(
    Deployment at,
    SignedRoster? from,
    bool Function(SignedRoster? held) reached,
  ) async {
    final batch = await Edge.history(
      at,
      from == null ? Int64.ZERO : Roster.fromBuffer(from.roster).version,
    );
    if (batch.isEmpty) {
      return from;
    }
    final held = await batch.fold<Future<SignedRoster?>>(Future.value(from), (
      previous,
      signed,
    ) async {
      final before = await previous;
      if (reached(before)) {
        return before;
      }
      final accepted = await signed.verified(
        current: before,
        deployment: at,
        tunnel: read(tunnel),
      );
      if (accepted == null) {
        throw const FormatException(
          "home holds a roster this device cannot verify",
        );
      }
      return signed;
    });
    return reached(held) ? held : _walked(at, held, reached);
  }
}
