import "dart:async";
import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/ssh/model/ssh_layout.dart";
import "package:island/ssh/ssh_access.dart";

const sshAsked = Event<void>(debugLabel: "sshAsked");

final sshAccess = Store<void>.accum((ctx) {
  final timer = Timer.periodic(
    const Duration(minutes: 2),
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
      final home = Platform.environment["HOME"];
      if (!Platform.isMacOS ||
          at == null ||
          home == null ||
          !ctx.read(active) ||
          !ctx.read(approved)) {
        return;
      }
      try {
        for (final line in await SshAccess(
          SshLayout.of(home),
        ).keep(at, DateTime.now())) {
          note(ctx, "ssh", line);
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
}, debugLabel: "sshAccess");
