import "dart:async";
import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_foreground_task/flutter_foreground_task.dart";
import "package:island/app/name.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/follow/streams.dart";
import "package:island/follow/task.dart";
import "package:island/follow/wake.dart";
import "package:island/island/keeper.dart";
import "package:island/island/model/applied.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/sampler.dart";
import "package:island/logs/store/shipping.dart";
import "package:island/ssh/store/ssh_store.dart";
import "package:island_tunnel/island_tunnel.dart";

const followAsked = Event<void>(debugLabel: "followAsked");
const followStopped = Event<void>(debugLabel: "followStopped");
const leaveAsked = Event<void>(debugLabel: "leaveAsked");
const statusReceived = Event<Object>(debugLabel: "statusReceived");
const statusAsked = Event<void>(debugLabel: "statusAsked");
const systemAsked = Event<void>(debugLabel: "systemAsked");

final system = Store<TunnelState?>.accum((ctx) {
  ctx
    ..read(linkSampler)
    ..on(systemAsked, (_) async* {
      try {
        systemRead(ctx, (state: await tunnel(ctx).state()));
      } on Object catch (error) {
        note(ctx, "follow", "reading the system's tunnel: ${described(error)}");
      }
    }, concurrency: Concurrency.drop)
    ..on(statusAsked, (_) async* {
      systemAsked(ctx);
    })
    ..on(deviceWoke, (_) async* {
      systemAsked(ctx);
    })
    ..on(tunnelRead, (_) async* {
      systemAsked(ctx);
    })
    ..on(systemRead, (read) async* {
      final state = read.state;
      yield state;
      try {
        if (state != null && state.up && !await tunnel(ctx).wanted()) {
          note(
            ctx,
            "follow",
            "the system shows the tunnel ${state.name} while island is off: "
                "stopping it",
          );
          await tunnel(ctx).down();
          systemAsked(ctx);
        }
      } on Object catch (error) {
        note(ctx, "follow", "reading the system's tunnel: ${described(error)}");
      }
    }, concurrency: Concurrency.queue);
  systemAsked(ctx);
  return null;
}, debugLabel: "system");

// The extension wrote an entry the app shows or ships by.
void _readAgain(StoreAcc<Object?> ctx, String key) => switch (key) {
  Keeper.rosterEntry => trustedAsked(ctx),
  Keeper.networkEntry => deploymentAsked(ctx),
  Keeper.logDrainEntry => logDrainAsked(ctx),
  _ => null,
};

final following = Store<Status>.accum((ctx) {
  void received(Object data) => statusReceived(ctx, data);
  // On iOS the tunnel's extension follows home itself, as Android's
  // foreground task does: the app starts it and shows what it says.
  final inExtension = tunnel(ctx).follows;
  final inProcess = !Platform.isAndroid && !inExtension;
  if (Platform.isAndroid) {
    FlutterForegroundTask.addTaskDataCallback(received);
  }
  ctx.read(linkSampler);
  var none = false;
  var on = false;
  Timer? backstop;
  var retryAt = 0;
  var attempts = 0;
  var starting = false;
  var tried = false;
  var came = false;
  var spent = false;
  void settled() {
    backstop?.cancel();
    backstop = null;
    retryAt = 0;
  }

  // The extension says nothing while it is down, so the app shows that.
  void shownDown([String? failure]) {
    if (on) {
      statusReceived(
        ctx,
        ctx
                .read(plan)
                ?.message(
                  failure: failure,
                  restart: (
                    attempt: attempts,
                    starting: starting,
                    retryAt: retryAt,
                  ),
                ) ??
            {
              "address": "",
              "fellows": const <Object?>[],
              "failure": failure,
              "starting": starting,
              "attempt": attempts,
              "retryAt": retryAt,
            },
      );
    }
  }

  Future<void> startExtension() async {
    settled();
    attempts++;
    starting = true;
    tried = false;
    came = false;
    if (attempts > 1) {
      note(ctx, "follow", "starting the tunnel again: attempt $attempts");
      shownDown();
    }
    // The extension's restart chain: one that stopped while island is on is
    // started again at once, one that did not come up on the next wake or
    // network event, and only if none comes, once after a minute.
    if (!spent) {
      retryAt = DateTime.now()
          .add(Applied.retryBackstop)
          .millisecondsSinceEpoch;
      backstop = Timer(Applied.retryBackstop, () {
        spent = true;
        unawaited(startExtension());
      });
    }
    try {
      await tunnel(ctx).follow();
    } on Object catch (error) {
      starting = false;
      note(
        ctx,
        "follow",
        "starting the tunnel failed, again on the next event: "
            "${described(error)}",
        error: true,
      );
      shownDown(described(error));
    }
    systemAsked(ctx);
  }

  Future<void> eventCame() async {
    shippingDue(ctx);
    if (on && !came && !starting) {
      spent = false;
      await startExtension();
    }
  }

  // The first list is only where the app starts from, and the tunnel's own
  // address comes and goes with each start: neither is a network event.
  final changes = inExtension
      ? tunnel(ctx)
            .networkChanges()
            .map((sites) {
              final own = ctx.read(plan)?.address;
              return sites
                  .where((site) => site.split(" ").first != own)
                  .toISet();
            })
            .distinct()
            .skip(1)
            .listen((_) => unawaited(eventCame()))
      : null;
  void shown() {
    final current = ctx.read(plan);
    if (on && inProcess && current != null) {
      statusReceived(
        ctx,
        current.message(
          failure: ctx.read(applied).failure,
          pairing: ctx.read(pairing),
          restart: ctx.read(restart),
        ),
      );
    }
  }

  ctx
    ..on(ctx.dispose, (_) async* {
      settled();
      await changes?.cancel();
      if (Platform.isAndroid) {
        FlutterForegroundTask.removeTaskDataCallback(received);
      }
    })
    ..on(held, (kept) async* {
      if (kept is! HeldMember) {
        none = none || kept is HeldNone;
        return;
      }
      final joined = none;
      none = false;
      if (joined || await tunnel(ctx).wanted()) {
        followAsked(ctx);
      } else {
        note(ctx, "follow", "island starts off, as the owner left it");
      }
    })
    ..on(statusAsked, (_) async* {
      if (!on) {
        return;
      }
      if (inProcess) {
        sampleAsked(ctx);
        shown();
      } else if (inExtension) {
        if (await tunnel(ctx).status() case final String text) {
          followerSaid(ctx, text);
        }
      } else {
        FlutterForegroundTask.sendDataToTask(Status.asked);
      }
    }, concurrency: Concurrency.drop)
    ..on(statusReceived, (data) async* {
      if (on) {
        yield Status.fromMessage(data);
      }
    })
    ..on(followAsked, (_) async* {
      if (ctx.current is! StatusRunning) {
        yield const Status.working("Connecting…");
      }
      if (Platform.isAndroid) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      if (!await tunnel(ctx).prepare()) {
        note(ctx, "follow", "the system did not allow the VPN");
        yield const Status.stopped();
        return;
      }
      await tunnel(ctx).setWanted(on: true);
      on = true;
      if (inProcess) {
        ctx
          ..read(active)
          ..read(linkSampler)
          ..read(wakeChain);
        activeSet(ctx, true);
        ctx
          ..read(streams)
          ..read(applied)
          ..read(ladderClock)
          ..read(kept)
          ..read(rotation)
          ..read(pairing)
          ..read(hubRoster)
          ..read(homeDigest)
          ..read(homeDirectory)
          ..read(sshAccess)
          ..read(logShipping);
        shown();
      } else if (inExtension) {
        ctx
          ..read(active)
          ..read(logShipping);
        activeSet(ctx, true);
        attempts = 0;
        spent = false;
        await startExtension();
      } else if (await FlutterForegroundTask.isRunningService) {
        final saved = await FlutterForegroundTask.getData<String>(
          key: Status.savedAs,
        );
        if (saved != null && ctx.current is! StatusRunning) {
          yield Status.saved(saved);
        }
        await FlutterForegroundTask.updateService(callback: followTask);
        FlutterForegroundTask.sendDataToTask(Status.asked);
      } else {
        await FlutterForegroundTask.startService(
          serviceId: 7400,
          notificationTitle: appName,
          notificationText: "Following home",
          callback: followTask,
        );
      }
      sampleAsked(ctx);
    }, concurrency: Concurrency.drop)
    ..on(followStopped, (_) async* {
      yield const Status.working("Disconnecting…");
      on = false;
      settled();
      await tunnel(ctx).setWanted(on: false);
      activeSet(ctx, false);
      if (Platform.isAndroid) {
        await FlutterForegroundTask.stopService();
      }
      await tunnel(ctx).down();
      sampleAsked(ctx);
      yield const Status.stopped();
    }, concurrency: Concurrency.drop);
  if (inExtension) {
    ctx
      ..read(system)
      ..on(followerSaid, (text) async* {
        if (on) {
          yield Status.saved(text);
        }
      })
      ..on(entryKept, (key) async* {
        _readAgain(ctx, key);
      })
      ..on(systemRead, (read) async* {
        if (!on) {
          return;
        }
        if (read.state == TunnelState.connected && !came) {
          settled();
          attempts = 0;
          starting = false;
          came = true;
          spent = false;
          statusAsked(ctx);
        } else if (read.state == TunnelState.connecting) {
          tried = true;
        } else if (read.state == TunnelState.disconnected && came) {
          note(ctx, "follow", "the tunnel stopped while island is on");
          await startExtension();
        } else if (read.state == TunnelState.disconnected && tried) {
          tried = false;
          starting = false;
          final why =
              await tunnel(ctx).lastError() ??
              "the system did not bring the tunnel up";
          note(ctx, "follow", "the tunnel did not start: $why", error: true);
          shownDown(why);
        }
      }, concurrency: Concurrency.queue)
      ..on(deviceWoke, (_) async* {
        // Said while the app was suspended, some of it may be lost.
        Keeper.followed.forEach((key) => _readAgain(ctx, key));
        await eventCame();
      });
  } else {
    ctx
      ..on(plan, (_) async* {
        shown();
      })
      ..on(applied, (_) async* {
        shown();
      })
      ..on(pairing, (_) async* {
        shown();
      })
      ..on(restart, (_) async* {
        shown();
      });
  }
  ctx.on(leaveAsked, (_) async* {
    yield const Status.working("Leaving the island…");
    on = false;
    settled();
    await tunnel(ctx).setWanted(on: false);
    activeSet(ctx, false);
    if (Platform.isAndroid) {
      await FlutterForegroundTask.stopService();
    }
    await tunnel(ctx).down();
    sampleAsked(ctx);
    await keeper(ctx).forget();
    heldChanged(ctx, const Held.none());
    yield const Status.stopped();
  }, concurrency: Concurrency.drop);
  return const Status.stopped();
}, debugLabel: "following");
