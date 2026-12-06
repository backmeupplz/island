import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/held.dart";

final streams = Store<void>.accum((ctx) {
  final subscriptions = <StreamSubscription<Object>>[];
  ClientChannel? channel;
  ResponseStream<WatchMembersResponse>? call;
  Timer? retry;
  void close() {
    retry?.cancel();
    unawaited(call?.cancel());
    call = null;
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
    subscriptions.clear();
    unawaited(channel?.terminate());
    channel = null;
  }

  void open(Deployment at) {
    close();
    final kept = ctx.read(held);
    if (!ctx.read(active) || kept is! HeldMember) {
      return;
    }
    final opened = Edge.island(at);
    channel = opened;
    final client = Edge.client(opened, kept.edgeBase);
    void again(Object _) {
      retry?.cancel();
      retry = Timer(const Duration(seconds: 3), () => open(at));
    }

    final watching = client.watchMembers(WatchMembersRequest());
    call = watching;
    subscriptions
      ..add(
        opened.onConnectionStateChanged.listen((state) {
          if (state == ConnectionState.idle ||
              state == ConnectionState.transientFailure) {
            again(state);
          }
        }),
      )
      ..add(
        watching.listen(
          (response) {
            if (response.hasDirectory()) {
              directoryHeard(ctx, response.directory);
            }
            if (response.hasRoster()) {
              edgeRosterHeard(ctx, response.roster);
            }
            neighboursMet(ctx, response.neighbours.toIList());
            if (response.offers.isNotEmpty) {
              pairsOffered(ctx, response.offers.toIList());
            }
          },
          onError: again,
          onDone: () => again(0),
        ),
      );
  }

  void reopen() {
    if (ctx.read(deployment) case final Deployment at) {
      open(at);
    }
  }

  ctx
    ..on(deployment, (_) async* {
      reopen();
    })
    ..on(held, (_) async* {
      reopen();
    })
    ..on(active, (on) async* {
      on ? reopen() : close();
    })
    ..on(ctx.dispose, (_) async* {
      close();
    });
  reopen();
}, debugLabel: "streams");
