import "dart:async";
import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/ssh/model/ssh_layout.dart";
import "package:island/ssh/model/termux.dart";
import "package:island/ssh/ssh_access.dart";
import "package:island/ssh/termux_access.dart";

const sshAsked = Event<void>(debugLabel: "sshAsked");

final sshAccess = Store<TermuxMissing?>.accum((ctx) {
  // Key freshness policy, like the edge key's rotation: home's revocation
  // list and this device's SSH certificate are renewed on this schedule.
  final timer = Timer.periodic(
    Platform.isAndroid ? const Duration(hours: 6) : const Duration(minutes: 2),
    (_) => sshAsked(ctx),
  );
  ctx
    ..on(ctx.dispose, (_) async* {
      timer.cancel();
    })
    ..on(approved, (yes) async* {
      if (yes) {
        sshAsked(ctx);
      }
    })
    ..on(sshAsked, (_) async* {
      final at = ctx.read(deployment);
      if (at == null || !ctx.read(approved)) {
        return;
      }
      try {
        if (Platform.isAndroid) {
          final kept = await TermuxAccess.through(
            tunnel(ctx),
            at,
          ).keep(DateTime.now());
          if (kept.line case final String line) {
            note(ctx, "ssh", line);
          }
          yield kept.missing;
        } else if (Platform.isMacOS && ctx.read(active)) {
          if (Platform.environment["HOME"] case final String home) {
            for (final line in await SshAccess(
              SshLayout.of(home),
            ).keep(at, DateTime.now())) {
              note(ctx, "ssh", line);
            }
          }
        }
      } on Object catch (error) {
        note(
          ctx,
          "ssh",
          "SSH access was not renewed: ${described(error)}",
          error: true,
        );
      }
    }, concurrency: Concurrency.drop);
  sshAsked(ctx);
  return null;
}, debugLabel: "sshAccess");
