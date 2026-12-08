import "dart:async";
import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/local.dart";
import "package:island/island/store/sampler.dart";
import "package:island/ssh/model/ssh_layout.dart";
import "package:island/ssh/model/termux.dart";
import "package:island/ssh/ssh_access.dart";
import "package:island/ssh/termux_access.dart";

const sshAsked = Event<void>(debugLabel: "sshAsked");

final sshAccess = Store<TermuxMissing?>.accum((ctx) {
  Timer? backstop;
  void renewed() {
    backstop?.cancel();
    // The SSH chain's one backstop: access is renewed when the roster
    // changes (which is what revokes), on approval, when the tunnel starts,
    // on a wake and on a network change; only if none of those comes for six
    // hours is it renewed anyway, well inside the certificate's half life.
    backstop = Timer(const Duration(hours: 6), () => sshAsked(ctx));
  }

  ctx
    ..on(ctx.dispose, (_) async* {
      backstop?.cancel();
    })
    ..on(trusted, (_) async* {
      sshAsked(ctx);
    })
    ..on(tunnelStarted, (_) async* {
      sshAsked(ctx);
    })
    ..on(networkChanged, (_) async* {
      sshAsked(ctx);
    })
    ..on(deviceWoke, (_) async* {
      sshAsked(ctx);
    })
    ..on(approved, (yes) async* {
      if (yes) {
        sshAsked(ctx);
      }
    })
    ..on(sshAsked, (_) async* {
      renewed();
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
