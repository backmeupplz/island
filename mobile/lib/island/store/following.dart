import "dart:async";
import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:flutter_foreground_task/flutter_foreground_task.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/follow/streams.dart";
import "package:island/follow/task.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/status.dart";
import "package:island/ssh/store/ssh_store.dart";
import "package:island_tunnel/island_tunnel.dart";

const followAsked = Event<void>(debugLabel: "followAsked");
const followStopped = Event<void>(debugLabel: "followStopped");
const leaveAsked = Event<void>(debugLabel: "leaveAsked");
const statusReceived = Event<Object>(debugLabel: "statusReceived");
const statusAsked = Event<void>(debugLabel: "statusAsked");
const systemRead = Event<({TunnelState? state})>(debugLabel: "systemRead");

final system = Store<TunnelState?>.accum((ctx) {
  var looking = false;
  Future<void> look() async {
    if (looking) {
      return;
    }
    looking = true;
    try {
      final state = await tunnel(ctx).state();
      systemRead(ctx, (state: state));
      if (state != null && state.up && !await tunnel(ctx).wanted()) {
        note(
          ctx,
          "follow",
          "the system shows the tunnel ${state.name} while island is off: "
              "stopping it",
        );
        await tunnel(ctx).down();
      }
    } on Object catch (error) {
      note(ctx, "follow", "reading the system's tunnel: ${described(error)}");
    } finally {
      looking = false;
    }
  }

  final timer = Timer.periodic(
    const Duration(seconds: 3),
    (_) => unawaited(look()),
  );
  ctx
    ..on(ctx.dispose, (_) async* {
      timer.cancel();
    })
    ..on(systemRead, (read) async* {
      yield read.state;
    });
  unawaited(look());
  return null;
}, debugLabel: "system");

final following = Store<Status>.accum((ctx) {
  void received(Object data) => statusReceived(ctx, data);
  final inExtension = tunnel(ctx).follows;
  final inProcess = !Platform.isAndroid && !inExtension;
  if (Platform.isAndroid) {
    FlutterForegroundTask.addTaskDataCallback(received);
  }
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
    retryAt = now.add(restartBackoff(attempts));
    note(
      ctx,
      "follow",
      "the tunnel stopped while island is on (the system shows it "
          "${state?.name ?? "unknown"}): starting it again, attempt $attempts",
    );
    await started();
  }

  Future<void> tick() async {
    switch (await tunnel(ctx).handshakes()) {
      case final Map<String, int> read:
        handshakesRead(ctx, read);
      case null:
        handshakesMissed(ctx);
    }
    tunnelRead(ctx, (digest: await tunnel(ctx).running()));
    final current = ctx.read(plan);
    if (current != null) {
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
        await tick();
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
        ctx.read(active);
        activeSet(ctx, true);
        ctx
          ..read(streams)
          ..read(applied)
          ..read(kept)
          ..read(rotation)
          ..read(pairing)
          ..read(hubRoster)
          ..read(homeDigest)
          ..read(homeDirectory)
          ..read(sshAccess);
        ticking?.cancel();
        ticking = Timer.periodic(
          const Duration(seconds: 5),
          (_) => unawaited(tick()),
        );
        unawaited(tick());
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
          notificationTitle: "island",
          notificationText: "Following home",
          callback: followTask,
        );
      }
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
    await keeper(ctx).forget();
    heldChanged(ctx, const Held.none());
    yield const Status.stopped();
  }, concurrency: Concurrency.drop);
  return const Status.stopped();
}, debugLabel: "following");
