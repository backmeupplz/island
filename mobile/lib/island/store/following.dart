import "dart:async";
import "dart:io";
import "dart:math";

import "package:caffeine/caffeine.dart";
import "package:flutter_foreground_task/flutter_foreground_task.dart";
import "package:island/app/name.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/follow/streams.dart";
import "package:island/follow/task.dart";
import "package:island/follow/wake.dart";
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

// iOS: how long the app waits before starting a stopped extension again.
Duration _restartBackoff(int attempt) =>
    Duration(seconds: min(60, 5 * pow(2, max(0, attempt - 1)).toInt()));

final following = Store<Status>.accum((ctx) {
  void received(Object data) => statusReceived(ctx, data);
  final inExtension = tunnel(ctx).follows;
  final inProcess = !Platform.isAndroid && !inExtension;
  if (Platform.isAndroid) {
    FlutterForegroundTask.addTaskDataCallback(received);
  }
  ctx.read(linkSampler);
  Timer? ticking;
  var none = false;
  var on = false;
  var attempts = 0;
  var retryAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<bool> started() async {
    try {
      return await tunnel(ctx).follow();
    } on Object catch (error) {
      note(ctx, "follow", "starting the tunnel: ${described(error)}");
      return false;
    }
  }

  // The extension keeps entries until it stops: wait for it before the app
  // forgets them.
  Future<void> stoppedFully() async {
    for (var waited = 0; inExtension && waited < 20; waited++) {
      final state = await tunnel(ctx).state();
      if (state == null || state == TunnelState.disconnected) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> look() async {
    final read = await tunnel(ctx).status();
    if (read != null) {
      attempts = 0;
      statusReceived(ctx, read);
      // The extension takes rosters and descriptors itself: read what it kept.
      trustedAsked(ctx);
      deploymentAsked(ctx);
      return;
    }
    final state = await tunnel(ctx).state();
    final now = DateTime.now();
    if (!on || (state?.up ?? false) || now.isBefore(retryAt)) {
      return;
    }
    attempts++;
    retryAt = now.add(_restartBackoff(attempts));
    note(
      ctx,
      "follow",
      "the tunnel stopped while island is on (the system shows it "
          "${state?.name ?? "unknown"}): starting it again, attempt $attempts",
    );
    await started();
  }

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

  // iOS: the extension's follower owns these; the app never builds them.
  if (!inExtension) {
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
  ctx
    ..on(ctx.dispose, (_) async* {
      ticking?.cancel();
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
      if (inExtension) {
        await look();
      } else if (inProcess) {
        sampleAsked(ctx);
        shown();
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
      if (inExtension) {
        attempts = 0;
        if (!await started()) {
          note(ctx, "follow", "the tunnel did not start");
        }
        ticking?.cancel();
        ticking = Timer.periodic(
          const Duration(seconds: 5),
          (_) => unawaited(look()),
        );
        unawaited(look());
      } else if (inProcess) {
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
      await tunnel(ctx).setWanted(on: false);
      activeSet(ctx, false);
      ticking?.cancel();
      if (Platform.isAndroid) {
        await FlutterForegroundTask.stopService();
      }
      await tunnel(ctx).down();
      sampleAsked(ctx);
      yield const Status.stopped();
    }, concurrency: Concurrency.drop);
  ctx.on(leaveAsked, (_) async* {
    yield const Status.working("Leaving the island…");
    on = false;
    await tunnel(ctx).setWanted(on: false);
    activeSet(ctx, false);
    ticking?.cancel();
    if (Platform.isAndroid) {
      await FlutterForegroundTask.stopService();
    }
    await tunnel(ctx).down();
    await stoppedFully();
    sampleAsked(ctx);
    await keeper(ctx).forget();
    heldChanged(ctx, const Held.none());
    yield const Status.stopped();
  }, concurrency: Concurrency.drop);
  return const Status.stopped();
}, debugLabel: "following");
