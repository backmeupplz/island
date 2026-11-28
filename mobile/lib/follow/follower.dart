import "dart:async";
import "dart:convert";
import "dart:io";
import "dart:math";

import "package:caffeine/caffeine.dart";
import "package:collection/collection.dart";
import "package:crypto/crypto.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:island/follow/directory.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/edge.dart";
import "package:island/island/keeper.dart";
import "package:island/island/model/applied.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/plan.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island_tunnel/island_tunnel.dart";

const followStarted = Event<void>(debugLabel: "followStarted");
const edgeRekeyed = Event<String>(debugLabel: "edgeRekeyed");
const hubRekeyed = Event<String>(debugLabel: "hubRekeyed");
const fellowRekeyed = Event<({String publicKey, String key})>(
  debugLabel: "fellowRekeyed",
);
const neighboursMet = Event<IList<Neighbour>>(debugLabel: "neighboursMet");
const rosterHeard = Event<SignedRoster>(debugLabel: "rosterHeard");
const directoryHeard = Event<SignedDirectory>(debugLabel: "directoryHeard");
const edgeRosterHeard = Event<SignedRoster>(debugLabel: "edgeRosterHeard");
const vouchedDigest = Event<List<int>>(debugLabel: "vouchedDigest");

final homeDigest = Store<List<int>?>.accum((ctx) {
  ctx
    ..on(vouchedDigest, (digest) async* {
      yield digest;
    })
    ..on(edgeRosterHeard, (signed) async* {
      final vouched = ctx.current;
      if (vouched != null &&
          const ListEquality<int>().equals(
            SignedRosterCheck.digest(signed.roster),
            vouched,
          )) {
        rosterHeard(ctx, signed);
      } else {
        hubRosterAsked(ctx);
      }
    }, concurrency: Concurrency.queue);
  return null;
}, debugLabel: "homeDigest");
const pairsAsked = Event<void>(debugLabel: "pairsAsked");
const handshakesRead = Event<Map<String, int>>(debugLabel: "handshakesRead");
const tunnelRead = Event<({String? digest})>(debugLabel: "tunnelRead");
const heldChanged = Event<Held>(debugLabel: "heldChanged");
const activeSet = Event<bool>(debugLabel: "activeSet");

final tunnel = Store<IslandTunnel>.accum(
  (_) => const IslandTunnel(),
  debugLabel: "tunnel",
);

final keeper = Store<Keeper>.accum((_) => const Keeper(), debugLabel: "keeper");

final active = Store<bool>.accum((ctx) {
  ctx.on(activeSet, (on) async* {
    yield on;
  });
  return Platform.isMacOS;
}, debugLabel: "active");

final held = Store<Held>.accum((ctx) {
  ctx
    ..on(followStarted, (_) async* {
      yield await keeper(ctx).read();
    }, concurrency: Concurrency.restart)
    ..on(heldChanged, (next) async* {
      yield next;
    });
  return const Held.unread();
}, debugLabel: "held");

const deploymentAsked = Event<void>(debugLabel: "deploymentAsked");

final deployment = Store<Deployment?>.accum((ctx) {
  ctx.on(deploymentAsked, (_) async* {
    yield await const Edge().deployment();
  }, concurrency: Concurrency.drop);
  deploymentAsked(ctx);
  return null;
}, debugLabel: "deployment");

const trustedAsked = Event<void>(debugLabel: "trustedAsked");

final trusted = Store<({SignedRoster signed, Roster roster})?>.accum((ctx) {
  ctx
    ..on(trustedAsked, (_) async* {
      if (await keeper(ctx).roster() case final SignedRoster signed) {
        yield (signed: signed, roster: Roster.fromBuffer(signed.roster));
      }
    }, concurrency: Concurrency.drop)
    ..on(rosterHeard, (signed) async* {
      final at = ctx.read(deployment);
      final current = ctx.current;
      if (at == null ||
          (current != null &&
              base64Encode(current.signed.roster) ==
                  base64Encode(signed.roster))) {
        return;
      }
      final accepted = await signed.verified(
        current: current?.signed,
        deployment: at,
        tunnel: tunnel(ctx),
      );
      if (accepted != null) {
        await keeper(ctx).keepRoster(signed);
        yield (signed: signed, roster: accepted);
      }
    }, concurrency: Concurrency.queue);
  trustedAsked(ctx);
  return null;
}, debugLabel: "trusted");

final pairKeys = Store<IMap<String, String>>.accum((ctx) {
  ctx
    ..on(pairsAsked, (_) async* {
      yield (await keeper(ctx).pairs()).lock;
    }, concurrency: Concurrency.drop)
    ..on(fellowRekeyed, (paired) async* {
      final next = ctx.current.add(paired.publicKey, paired.key);
      await keeper(ctx).keepPairs(next.unlock);
      yield next;
    }, concurrency: Concurrency.queue);
  pairsAsked(ctx);
  return const IMapConst({});
}, debugLabel: "pairKeys");

const hubRosterAsked = Event<void>(debugLabel: "hubRosterAsked");

final hubRoster = Store<void>.accum((ctx) {
  final timer = Timer.periodic(
    const Duration(minutes: 2),
    (_) => hubRosterAsked(ctx),
  );
  ctx
    ..on(ctx.dispose, (_) async* {
      timer.cancel();
    })
    ..on(hubRosterAsked, (_) async* {
      final at = ctx.read(deployment);
      if (at == null || !ctx.read(active)) {
        return;
      }
      try {
        await syncWithHome(ctx, at);
      } on Object catch (_) {}
    }, concurrency: Concurrency.drop);
}, debugLabel: "hubRoster");

Future<void> syncWithHome(StoreAcc<Object?> ctx, Deployment at) async {
  final homeHolds = await Edge.current(at);
  final mine = ctx.read(trusted)?.roster.version ?? Int64.ZERO;
  final theirs = homeHolds == null
      ? Int64.ZERO
      : Roster.fromBuffer(homeHolds.roster).version;
  if (theirs.unsigned > mine.unsigned) {
    var after = mine;
    while (true) {
      final batch = await Edge.history(at, after);
      if (batch.isEmpty) {
        break;
      }
      for (final signed in batch) {
        rosterHeard(ctx, signed);
      }
      after = Roster.fromBuffer(batch.last.roster).version;
      if (after.unsigned >= theirs.unsigned) {
        break;
      }
    }
  } else if (theirs.unsigned < mine.unsigned) {
    for (final signed in await keeper(ctx).history()) {
      if (Roster.fromBuffer(signed.roster).version.unsigned > theirs.unsigned) {
        await Edge.deliver(at, signed);
      }
    }
  }
}

const hubEndpointAsked = Event<void>(debugLabel: "hubEndpointAsked");

final savedHub = Store<String?>.accum((ctx) {
  ctx.on(hubEndpointAsked, (_) async* {
    yield await keeper(ctx).hubEndpoint();
  }, concurrency: Concurrency.drop);
  hubEndpointAsked(ctx);
  return null;
}, debugLabel: "savedHub");

const ownKeyAsked = Event<String>(debugLabel: "ownKeyAsked");

final ownKey = Store<String?>.accum((ctx) {
  ctx
    ..on(ownKeyAsked, (private) async* {
      yield await tunnel(ctx).publicKey(private);
    }, concurrency: Concurrency.restart)
    ..on(held, (kept) async* {
      if (kept case HeldMember(:final privateKey)) {
        ownKeyAsked(ctx, privateKey);
      }
    });
  if (held(ctx) case HeldMember(:final privateKey)) {
    ownKeyAsked(ctx, privateKey);
  }
  return null;
}, debugLabel: "ownKey");

final approved = Store<bool>.derive((ctx) {
  final at = deployment(ctx);
  final own = ownKey(ctx);
  final roster = trusted(ctx)?.roster;
  return at != null &&
      own != null &&
      (!at.lockdown || roster?.admitting(own) != null);
}, debugLabel: "approved");

final plan = Store<Plan?>.accum((ctx) {
  Plan? fresh() => switch ((held(ctx), ctx.read(deployment))) {
    (HeldMember(:final privateKey, :final membership), final Deployment at) =>
      switch ((membership.plan(privateKey, at), ctx.read(savedHub))) {
        (final Plan planned, final String endpoint) => planned.movedHub(
          endpoint,
        ),
        (final planned, _) => planned,
      },
    _ => null,
  };
  ctx
    ..on(held, (_) async* {
      yield fresh();
    })
    ..on(deployment, (_) async* {
      yield ctx.current ?? fresh();
    })
    ..on(savedHub, (endpoint) async* {
      if (ctx.current case final Plan current
          when endpoint != null && current.hub.endpoint == null) {
        yield current.movedHub(endpoint);
      }
    })
    ..on(edgeRekeyed, (key) async* {
      yield ctx.current?.rekeyedEdge(key);
    })
    ..on(hubRekeyed, (key) async* {
      yield ctx.current?.rekeyedHub(key);
    })
    ..on(fellowRekeyed, (paired) async* {
      yield ctx.current?.rekeyedFellow(paired.publicKey, paired.key);
    })
    ..on(neighboursMet, (listed) async* {
      final at = ctx.read(deployment);
      if (ctx.current case final Plan current when at != null) {
        final roster = ctx.read(trusted)?.roster;
        yield current.met(
          listed
              .map((neighbour) => neighbour.fellow(roster, at))
              .nonNulls
              .toIList(),
          ctx.read(pairKeys).unlock,
        );
      }
    })
    ..on(directoryHeard, (signed) async* {
      final at = ctx.read(deployment);
      if (at == null) {
        return;
      }
      final endpoints = await signed.located(
        at: at,
        tunnel: tunnel(ctx),
        now: DateTime.now(),
      );
      if (endpoints != null) {
        vouchedDigest(ctx, endpoints.rosterDigest);
        final held = ctx.read(trusted)?.roster.version.unsigned ?? BigInt.zero;
        if (endpoints.rosterVersion.unsigned > held) {
          hubRosterAsked(ctx);
        }
        if (endpoints.hub case final String hub
            when hub != ctx.read(savedHub)) {
          await keeper(ctx).keepHubEndpoint(hub);
          hubEndpointAsked(ctx);
        }
        yield ctx.current?.located(endpoints);
      }
    }, concurrency: Concurrency.queue)
    ..on(handshakesRead, (handshakes) async* {
      yield ctx.current?.routed(handshakes, DateTime.now());
    });
  return fresh();
}, debugLabel: "plan");

const applyAsked = Event<void>(debugLabel: "applyAsked");

final applied = Store<Applied>.accum((ctx) {
  Timer? again;
  var since = DateTime.now();
  var restarted = DateTime.fromMillisecondsSinceEpoch(0);
  Stream<Applied> apply(Plan? next) async* {
    final config = next?.config;
    if (config == null || config == ctx.current.config) {
      return;
    }
    try {
      await tunnel(
        ctx,
      ).apply(config, edge: next?.edge.allowedIps.first.split("/").first);
      since = DateTime.now();
      yield Applied(config: config);
    } on Object catch (error) {
      yield Applied(config: ctx.current.config, failure: "$error");
      again?.cancel();
      again = Timer(const Duration(seconds: 5), () => applyAsked(ctx));
    }
  }

  ctx
    ..on(ctx.dispose, (_) async* {
      again?.cancel();
    })
    ..on(plan, apply, concurrency: Concurrency.queue)
    ..on(
      applyAsked,
      (_) => apply(ctx.read(plan)),
      concurrency: Concurrency.queue,
    )
    ..on(handshakesRead, (read) async* {
      final current = ctx.read(plan);
      if (current == null || ctx.current.config == null) {
        return;
      }
      final now = DateTime.now();
      final heard = DateTime.fromMillisecondsSinceEpoch(
        [
          current.hub.publicKey,
          current.edge.publicKey,
        ].map((key) => read[key] ?? 0).reduce(min),
      );
      final quiet = heard.isAfter(since) ? heard : since;
      if (now.difference(quiet) > Applied.silentFor &&
          now.difference(restarted) > Applied.restartEvery) {
        restarted = now;
        await tunnel(ctx).down();
        yield const Applied();
        applyAsked(ctx);
      }
    }, concurrency: Concurrency.drop)
    ..on(tunnelRead, (running) async* {
      final config = ctx.read(plan)?.config;
      if (config != null && running.digest != config.digest) {
        yield const Applied();
        applyAsked(ctx);
      }
    }, concurrency: Concurrency.drop);
  applyAsked(ctx);
  return const Applied();
}, debugLabel: "applied");

extension ConfigDigest on String {
  String get digest => sha256.convert(utf8.encode(this)).toString();
}
