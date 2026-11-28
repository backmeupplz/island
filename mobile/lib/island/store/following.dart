import "dart:async";
import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:flutter_foreground_task/flutter_foreground_task.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/streams.dart";
import "package:island/follow/task.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/status.dart";

const followAsked = Event<void>(debugLabel: "followAsked");
const followStopped = Event<void>(debugLabel: "followStopped");
const leaveAsked = Event<void>(debugLabel: "leaveAsked");
const statusReceived = Event<Object>(debugLabel: "statusReceived");

final following = Store<Status>.accum((ctx) {
  void received(Object data) => statusReceived(ctx, data);
  final inProcess = !Platform.isAndroid;
  if (!inProcess) {
    FlutterForegroundTask.addTaskDataCallback(received);
  }
  Timer? ticking;
  ctx
    ..on(ctx.dispose, (_) async* {
      ticking?.cancel();
      if (!inProcess) {
        FlutterForegroundTask.removeTaskDataCallback(received);
      }
    })
    ..on(held, (kept) async* {
      if (kept is HeldMember) {
        followAsked(ctx);
      }
    })
    ..on(statusReceived, (data) async* {
      yield Status.fromMessage(data);
    })
    ..on(followAsked, (_) async* {
      if (ctx.current is! StatusRunning) {
        yield const Status.working("Connecting…");
      }
      if (!inProcess) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      if (!await tunnel(ctx).prepare()) {
        yield const Status.stopped();
        return;
      }
      if (inProcess) {
        activeSet(ctx, true);
        ctx
          ..read(streams)
          ..read(applied)
          ..read(kept)
          ..read(rotation)
          ..read(pairing)
          ..read(hubRoster)
          ..read(homeDigest);
        ticking?.cancel();
        ticking = Timer.periodic(const Duration(seconds: 5), (_) async {
          handshakesRead(ctx, await tunnel(ctx).handshakes());
          tunnelRead(ctx, (digest: await tunnel(ctx).running()));
          final current = ctx.read(plan);
          if (current != null) {
            statusReceived(
              ctx,
              current.message(
                failure: ctx.read(applied).failure,
                pairing: ctx.read(pairing),
              ),
            );
          }
        });
      } else if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.updateService(callback: followTask);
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
      activeSet(ctx, false);
      ticking?.cancel();
      if (!inProcess) {
        await FlutterForegroundTask.stopService();
      }
      await tunnel(ctx).down();
      yield const Status.stopped();
    }, concurrency: Concurrency.drop);
  ctx.on(leaveAsked, (_) async* {
    yield const Status.working("Leaving the island…");
    activeSet(ctx, false);
    ticking?.cancel();
    if (!inProcess) {
      await FlutterForegroundTask.stopService();
    }
    await tunnel(ctx).down();
    await keeper(ctx).forget();
    heldChanged(ctx, const Held.none());
    yield const Status.stopped();
  }, concurrency: Concurrency.drop);
  return const Status.stopped();
}, debugLabel: "following");
