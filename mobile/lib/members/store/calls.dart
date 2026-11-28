import "package:caffeine/caffeine.dart";
import "package:collection/collection.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/held.dart";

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
    for (var tries = 0; tries < 40; tries++) {
      final held = read(trusted)?.signed;
      if (homeHolds == null ||
          (held != null &&
              const ListEquality<int>().equals(
                held.roster,
                homeHolds.roster,
              ))) {
        return held;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    throw const FormatException(
      "home and this device hold different rosters; try again in a minute",
    );
  }
}
