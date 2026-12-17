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
const homeDirectoryOutcome = Event<String?>(debugLabel: "homeDirectoryOutcome");
const homeDirectoryStreamless = Event<void>(
  debugLabel: "homeDirectoryStreamless",
);

final homeDirectory = Store<String?>.accum((ctx) {
  StreamSubscription<SignedDirectory>? listening;
  Timer? liveness;
  var streamless = false;
  void close() {
    liveness?.cancel();
    unawaited(listening?.cancel());
    listening = null;
  }

  void listened() {
    liveness?.cancel();
    // Stream liveness: home's directory stream speaks at least every 20 s,
    // so a minute without a word means home is gone and the stream is opened
    // again. Against a hub without WatchDirectory the same timer asks
    // Hub.Directory again, well before the directory it signed ages out.
    liveness = Timer(const Duration(minutes: 1), () => homeDirectoryDue(ctx));
  }

  ctx
    ..on(ctx.dispose, (_) async* {
      close();
    })
    ..on(active, (on) async* {
      if (!on) {
        close();
        streamless = false;
      }
    })
    ..on(approved, (yes) async* {
      if (yes && listening == null) {
        homeDirectoryDue(ctx);
      }
    })
    ..on(homeDirectoryOutcome, (outcome) async* {
      yield outcome;
    })
    ..on(homeDirectoryStreamless, (_) async* {
      if (!streamless) {
        streamless = true;
        note(
          ctx,
          "follow",
          "home does not offer the directory stream: asking for its "
              "directory instead",
        );
        homeDirectoryDue(ctx);
      }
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
      close();
      listened();
      final IList<String> offered;
      try {
        final own = [
          for (final face in await NetworkInterface.list())
            for (final address in face.addresses) address.address,
        ].toIList();
        localsRead(ctx, own);
        final port = await tunnel(ctx).listenPort() ?? current.listenPort;
        offered = Ladder.accepted(at.subnet, [
          for (final address in own) ?Plan.endpointFrom(address, port),
        ]);
      } on Object catch (error) {
        yield described(error);
        return;
      }
      if (streamless) {
        try {
          homeDirectoryHeard(
            ctx,
            await Edge.hubDirectory(at, offered, current.start),
          );
          yield null;
        } on Object catch (error) {
          yield described(error);
        }
        return;
      }
      listening = Edge.watchDirectory(at, offered, current.start).listen(
        (directory) {
          listened();
          homeDirectoryHeard(ctx, directory);
          ctx.fire(homeDirectoryOutcome, null);
        },
        onError: (Object error) => error is HubStreamless
            ? homeDirectoryStreamless(ctx)
            : ctx.fire(homeDirectoryOutcome, described(error)),
        cancelOnError: true,
      );
    }, concurrency: Concurrency.restart);
  return null;
}, debugLabel: "homeDirectory");
