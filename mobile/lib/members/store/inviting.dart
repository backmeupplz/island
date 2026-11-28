import "package:caffeine/caffeine.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/calls.dart";

const inviteAsked = Event<void>(debugLabel: "inviteAsked");
const inviteCopied = Event<String>(debugLabel: "inviteCopied");

final inviting = Store<Inviting>.accum((ctx) {
  ctx
    ..on(inviteCopied, (text) async* {
      await tunnel(ctx).copySecret(text, const Duration(minutes: 10));
    }, concurrency: Concurrency.drop)
    ..on(inviteAsked, (_) async* {
      yield const Inviting.working();
      try {
        yield Inviting.open(
          await ctx.island((client) => client.invite(InviteRequest(pin: true))),
        );
      } on GrpcError catch (error) {
        yield Inviting.failed(error.message ?? error.codeName);
      } on Object catch (error) {
        yield Inviting.failed("$error");
      }
    }, concurrency: Concurrency.restart);
  return const Inviting.idle();
}, debugLabel: "inviting");
