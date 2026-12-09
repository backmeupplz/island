import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/members.dart";

typedef CheckedProposal = ({
  SignedRoster signed,
  Roster roster,
  LockKey by,
  IList<LockKey> valid,
  Deployment? network,
});

final checkedProposal = Store<CheckedProposal?>.accum((ctx) {
  ({SignedRoster proposal, SignedRoster? current, Deployment at})? checkedFor;

  Stream<CheckedProposal?> check(Listing listed) async* {
    final at = ctx.read(deployment);
    if (listed case ListingListed(:final SignedRoster proposal)
        when at != null) {
      final current = ctx.read(trusted)?.signed;
      final asked = (proposal: proposal, current: current, at: at);
      if (asked == checkedFor) {
        return;
      }
      final checked = await proposal.proposed(
        current: current,
        deployment: at,
        tunnel: tunnel(ctx),
      );
      checkedFor = asked;
      yield checked == null
          ? null
          : (
              signed: proposal,
              roster: checked.roster,
              by: checked.by,
              valid: checked.valid,
              network: checked.network,
            );
    } else {
      checkedFor = null;
      yield null;
    }
  }

  ctx
    ..on(listing, check, concurrency: Concurrency.restart)
    ..on(
      trusted,
      (_) => check(ctx.read(listing)),
      concurrency: Concurrency.restart,
    );
  return null;
}, debugLabel: "checkedProposal");

final actionRunning = Store<bool>.derive(
  (ctx) => switch (listing(ctx)) {
    ListingListed(:final working) => working != null,
    _ => false,
  },
  debugLabel: "actionRunning",
);
