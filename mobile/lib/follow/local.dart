import "dart:async";
import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/plan.dart";

const localsRead = Event<IList<String>>(debugLabel: "localsRead");
const networkChanged = Event<IList<String>>(debugLabel: "networkChanged");
const homeDirectoryHeard = Event<SignedDirectory>(
  debugLabel: "homeDirectoryHeard",
);
const homeDirectoryDue = Event<void>(debugLabel: "homeDirectoryDue");

final homeDirectory = Store<String?>.accum((ctx) {
  final timer = Timer.periodic(
    const Duration(seconds: 30),
    (_) => homeDirectoryDue(ctx),
  );
  final first = Timer(const Duration(seconds: 1), () => homeDirectoryDue(ctx));
  var moved = false;
  final changes = tunnel(ctx).networkChanges().listen((own) {
    moved = true;
    networkChanged(ctx, own.toIList());
    homeDirectoryDue(ctx);
  });
  ctx
    ..on(ctx.dispose, (_) async* {
      timer.cancel();
      first.cancel();
      await changes.cancel();
    })
    ..on(homeDirectoryDue, (_) async* {
      final at = ctx.read(deployment);
      final current = ctx.read(plan);
      if (!ctx.read(active) ||
          !ctx.read(approved) ||
          at == null ||
          current == null) {
        return;
      }
      moved = false;
      try {
        final own = [
          for (final face in await NetworkInterface.list())
            for (final address in face.addresses) address.address,
        ].toIList();
        localsRead(ctx, own);
        final port = await tunnel(ctx).listenPort() ?? current.listenPort;
        final offered = Ladder.accepted(at.subnet, [
          for (final address in own) ?Plan.endpointFrom(address, port),
        ]);
        homeDirectoryHeard(
          ctx,
          await Edge.hubDirectory(at, offered, current.start),
        );
        yield null;
      } on Object catch (error) {
        yield described(error);
      }
      if (moved) {
        Timer.run(() => homeDirectoryDue(ctx));
      }
    }, concurrency: Concurrency.drop);
  return null;
}, debugLabel: "homeDirectory");
