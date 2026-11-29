import "package:caffeine/caffeine.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/calls.dart";

const inviteAsked = Event<String>(debugLabel: "inviteAsked");
const inviteCopied = Event<String>(debugLabel: "inviteCopied");

final inviting = Store<Inviting>.accum((ctx) {
  ctx
    ..on(inviteCopied, (text) async* {
      await tunnel(ctx).copySecret(text, const Duration(minutes: 10));
    }, concurrency: Concurrency.drop)
    ..on(inviteAsked, (named) async* {
      final slot = named.isEmpty ? null : named;
      yield Inviting.working(slot: slot);
      try {
        yield Inviting.open(
          await ctx.island(
            (client) => client.invite(InviteRequest(pin: true, slot: slot)),
          ),
          slot: slot,
        );
      } on GrpcError catch (error) {
        yield Inviting.failed(error.message ?? error.codeName, slot: slot);
      } on Object catch (error) {
        yield Inviting.failed("$error", slot: slot);
      }
    }, concurrency: Concurrency.restart);
  return const Inviting.idle();
}, debugLabel: "inviting");
