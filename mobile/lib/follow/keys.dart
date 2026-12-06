import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:collection/collection.dart";
import "package:crypto/crypto.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/model/rotation.dart";
import "package:island/follow/pairer.dart";
import "package:island/follow/rotator.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/keys.dart";
import "package:island/island/model/plan.dart";

const pairsOffered = Event<IList<PairOffer>>(debugLabel: "pairsOffered");
const rotationDue = Event<void>(debugLabel: "rotationDue");
const pairingDue = Event<void>(debugLabel: "pairingDue");
const fellowPairingDue = Event<String>(debugLabel: "fellowPairingDue");

final kept = Store<({String edge, String hub})?>.accum((ctx) {
  ctx.on(plan, (next) async* {
    if (next == null) {
      return;
    }
    final keys = (edge: next.edge.presharedKey, hub: next.hub.presharedKey);
    if (keys != ctx.current) {
      await keeper(ctx).rekeyed(edge: keys.edge, hub: keys.hub);
      yield keys;
    }
  }, concurrency: Concurrency.queue);
  return null;
}, debugLabel: "kept");

final rotation = Store<Rotation>.accum((ctx) {
  final timer = Timer.periodic(Rotation.every, (_) => rotationDue(ctx));
  DateTime? unheardSince;
  ctx
    ..on(ctx.dispose, (_) async* {
      timer.cancel();
    })
    ..on(held, (kept) async* {
      if (kept is HeldMember) {
        if (await keeper(ctx).pendingEdge() case final String left) {
          yield Rotation(fallback: left, switched: DateTime.now());
        }
      }
    })
    ..on(rotationDue, (_) async* {
      final current = ctx.read(plan);
      final at = ctx.read(deployment);
      if (!ctx.read(active) || current == null || at == null) {
        return;
      }
      if (held(ctx) case HeldMember(:final edgeBase)) {
        try {
          final rotated = await Rotator(tunnel(ctx))
              .rotate(at, edgeBase, keeper(ctx).keepPendingEdge);
          switch (rotated) {
            case RotatedConfirmed(:final key):
              edgeRekeyed(ctx, key);
              await keeper(ctx).keepPendingEdge(null);
              yield const Rotation();
            case RotatedUnanswered(:final key):
              note(
                ctx,
                "follow",
                "the edge did not confirm the new key: using it, the old one "
                    "kept as a fallback",
              );
              edgeRekeyed(ctx, key);
              yield Rotation(
                fallback: current.edge.presharedKey,
                switched: DateTime.now(),
              );
            case RotatedRefused():
              note(ctx, "follow", "the edge refused to confirm a new key");
              await keeper(ctx).keepPendingEdge(null);
          }
        } on Object catch (error) {
          note(ctx, "follow", "rotating the edge's key: ${described(error)}");
          return;
        }
      }
    }, concurrency: Concurrency.drop)
    ..on(active, (_) async* {
      unheardSince = null;
    })
    ..on(handshakesRead, (handshakes) async* {
      final current = ctx.read(plan);
      if (current == null || !ctx.read(active)) {
        return;
      }
      final handshake = handshakes[current.edge.publicKey] ?? 0;
      final now = DateTime.now();
      final unheard = handshake > 0 ? null : unheardSince ?? now;
      unheardSince = unheard;
      final judged = unheard?.millisecondsSinceEpoch ?? handshake;
      if (ctx.current.heard(handshake)) {
        await keeper(ctx).keepPendingEdge(null);
        yield const Rotation();
      } else if (held(ctx) case HeldMember(:final edgeBase)
          when ctx.current.stale(judged, now)) {
        final turned = ctx.current.cycled(
          current.edge.presharedKey,
          edgeBase,
          now,
        );
        note(
          ctx,
          "follow",
          "no handshake with the edge for "
              "${Rotation.staleAfter.inSeconds} s: trying key "
              "${turned.next.cycle.indexOf(turned.key) + 1} of "
              "${turned.next.cycle.length}",
        );
        edgeRekeyed(ctx, turned.key);
        yield turned.next;
      }
    });
  return const Rotation();
}, debugLabel: "rotation");

final pairing = Store<String?>.accum((ctx) {
  final answered = <String>{};
  final waiting = <String, ({String previous, DateTime at, String key})>{};
  final confirmed = <String, String>{};
  unawaited(keeper(ctx).confirmed().then(confirmed.addAll));
  var handshakeTimes = const <String, int>{};
  final timer = Timer.periodic(Rotation.every, (_) => pairingDue(ctx));
  final first = Timer(const Duration(seconds: 2), () => pairingDue(ctx));
  var tried = DateTime.fromMillisecondsSinceEpoch(0);
  Pairer? pairer() {
    final at = ctx.read(deployment);
    final own = ctx.read(ownKey);
    final kept = held(ctx);
    return at == null || own == null || kept is! HeldMember
        ? null
        : Pairer(tunnel(ctx), at, own, kept.privateKey, kept.edgeBase);
  }

  bool silent(String peer, DateTime now) =>
      now.difference(
        DateTime.fromMillisecondsSinceEpoch(handshakeTimes[peer] ?? 0),
      ) >
      const Duration(minutes: 3);

  final failures = <String, int>{};
  final retries = <String, Timer>{};
  final refused = <String>{};

  void adopted(String peer, String previous, String key) {
    waiting[peer] = (
      previous: waiting[peer]?.previous ?? confirmed[peer] ?? previous,
      at: DateTime.now(),
      key: key,
    );
    final current = ctx.read(plan);
    if (peer == current?.hub.publicKey) {
      hubRekeyed(ctx, key);
    } else {
      fellowRekeyed(ctx, (publicKey: peer, key: key));
    }
  }

  Future<void> pairWith(Pairer made, Fellow fellow) async {
    final peer = fellow.publicKey;
    try {
      adopted(
        peer,
        fellow.presharedKey,
        await made.initiate(
          peer,
          machine: fellow.machine ? fellow.address : null,
        ),
      );
      failures.remove(peer);
      retries.remove(peer)?.cancel();
    } on Object catch (error) {
      if (error is GrpcError && error.code == StatusCode.permissionDenied) {
        failures.remove(peer);
        retries.remove(peer)?.cancel();
        fellowUnconfirmed(ctx, peer);
        if (refused.add(peer)) {
          note(
            ctx,
            "follow",
            "the edge refuses pairing with ${fellow.name}: "
                "${described(error)}; not offering again until it lists it",
          );
        }
        return;
      }
      final failed = failures[peer] = (failures[peer] ?? 0) + 1;
      final wait = Rotation.retryAfter(failed);
      retries[peer]?.cancel();
      retries[peer] = Timer(wait, () => fellowPairingDue(ctx, peer));
      fellowUnconfirmed(ctx, peer);
      if (fellow.machine) {
        note(
          ctx,
          "follow",
          "pairing with ${fellow.name} failed: ${described(error)}; "
              "trying again in ${wait.inSeconds} s",
        );
      }
    }
  }

  ctx
    ..on(ctx.dispose, (_) async* {
      timer.cancel();
      first.cancel();
      for (final retry in retries.values) {
        retry.cancel();
      }
    })
    ..on(handshakesRead, (read) async* {
      handshakeTimes = read;
      final current = ctx.read(plan);
      final now = DateTime.now();
      final keys = {
        if (current != null) current.hub.publicKey: current.hub.presharedKey,
        for (final fellow in current?.neighbours ?? const <Fellow>[])
          fellow.publicKey: fellow.presharedKey,
      };
      for (final MapEntry(key: peer, value: key) in keys.entries) {
        final last = DateTime.fromMillisecondsSinceEpoch(read[peer] ?? 0);
        final expecting = waiting[peer];
        final after = expecting != null
            ? last.isAfter(expecting.at) && key == expecting.key
            : !confirmed.containsKey(peer) &&
                  (read[peer] ?? 0) > 0 &&
                  now.difference(last) < const Duration(minutes: 2);
        if (after) {
          if (confirmed[peer] != key) {
            confirmed[peer] = key;
            unawaited(keeper(ctx).keepConfirmed(Map.of(confirmed)));
          }
          waiting.remove(peer);
        }
      }
      for (final MapEntry(key: peer, value: pending)
          in waiting.entries.toList()) {
        if (now.difference(pending.at) > const Duration(minutes: 3)) {
          waiting.remove(peer);
          note(
            ctx,
            "follow",
            "no handshake on the new key with ${PlanChanges.short(peer)} "
                "for three minutes: back to the previous key",
          );
          if (peer == current?.hub.publicKey) {
            hubRekeyed(ctx, pending.previous);
          } else {
            fellowRekeyed(ctx, (publicKey: peer, key: pending.previous));
          }
        }
      }
      final home = current == null ? 0 : read[current.hub.publicKey] ?? 0;
      if (ctx.current != null &&
          home > 0 &&
          now.difference(DateTime.fromMillisecondsSinceEpoch(home)) <
              Plan.freshFor) {
        yield null;
      }
      if (current != null &&
          !current.hubFresh &&
          now.difference(tried) > const Duration(seconds: 30)) {
        pairingDue(ctx);
      }
    })
    ..on(pairingDue, (_) async* {
      final current = ctx.read(plan);
      final made = pairer();
      final at = ctx.read(deployment);
      if (!ctx.read(active) ||
          !ctx.read(approved) ||
          current == null ||
          made == null ||
          at == null) {
        return;
      }
      final now = DateTime.now();
      tried = now;
      try {
        final previous = current.hub.presharedKey;
        adopted(
          current.hub.publicKey,
          previous,
          await made.initiate(
            current.hub.publicKey,
            silent: silent(current.hub.publicKey, now),
            hub: at.hubSigning,
          ),
        );
        note(ctx, "follow", "paired with home: a new key for the home link");
        yield null;
      } on Object catch (error) {
        final reason = error is GrpcError
            ? error.message ?? error.codeName
            : "$error";
        note(ctx, "follow", "pairing with home failed: ${described(error)}");
        yield "Pairing with home failed: $reason";
      }
      for (final fellow in current.neighbours) {
        if ((fellow.machine || made.own.compareTo(fellow.publicKey) < 0) &&
            !refused.contains(fellow.publicKey) &&
            !retries.containsKey(fellow.publicKey)) {
          await pairWith(made, fellow);
        }
      }
    }, concurrency: Concurrency.drop)
    ..on(fellowStartedAgain, (peer) async* {
      final own = ctx.read(ownKey);
      final fellow = ctx
          .read(plan)
          ?.neighbours
          .firstWhereOrNull((fellow) => fellow.publicKey == peer);
      if (own != null &&
          fellow != null &&
          !refused.contains(peer) &&
          (fellow.machine || own.compareTo(peer) < 0)) {
        retries.remove(peer)?.cancel();
        fellowPairingDue(ctx, peer);
      }
    })
    ..on(fellowPairingDue, (peer) async* {
      retries.remove(peer);
      final made = pairer();
      final fellow = ctx
          .read(plan)
          ?.neighbours
          .firstWhereOrNull((fellow) => fellow.publicKey == peer);
      if (!ctx.read(active) ||
          !ctx.read(approved) ||
          made == null ||
          fellow == null ||
          refused.contains(peer)) {
        failures.remove(peer);
        return;
      }
      await pairWith(made, fellow);
    }, concurrency: Concurrency.queue)
    ..on(neighboursMet, (listed) async* {
      refused.removeAll(listed.map((neighbour) => neighbour.publicKey));
    })
    ..on(pairsOffered, (offers) async* {
      final known = ctx
          .read(plan)
          ?.neighbours
          .map((fellow) => fellow.publicKey);
      final made = pairer();
      if (made == null || known == null) {
        return;
      }
      final fellows = {
        for (final fellow in ctx.read(plan)?.neighbours ?? const <Fellow>[])
          fellow.publicKey: fellow.presharedKey,
      };
      final now = DateTime.now();
      for (final offer in offers.take(16)) {
        final current = fellows[offer.fromKey] ?? "";
        final String identity;
        try {
          identity = await made.proofKey(offer.fromKey);
        } on Object catch (_) {
          continue;
        }
        final issued = offer.issuedUnix.toInt();
        final timely =
            (now.millisecondsSinceEpoch ~/ 1000 - issued).abs() <= 30;
        final proven = const ListEquality<int>().equals(
          identity.pairMac(
            PairProof.offerBytes(
              offer.fromKey,
              made.own,
              offer.kemPublicKey,
              issued,
            ),
          ),
          offer.proof,
        );
        if (answered.length > 1024) {
          answered.clear();
        }
        if (answered.add(sha256.convert(offer.kemPublicKey).toString()) &&
            timely &&
            known.contains(offer.fromKey) &&
            proven) {
          try {
            await made.respond(
              offer,
              identity,
              (key) => adopted(offer.fromKey, current, key),
            );
          } on Object catch (_) {}
        }
      }
    }, concurrency: Concurrency.queue);
  return null;
}, debugLabel: "pairing");
