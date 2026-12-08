import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/island/store/following.dart";
import "package:island/island/store/sampler.dart";
import "package:island_tunnel/island_tunnel.dart";

const extensionRead = Event<({ExtensionState? state})>(
  debugLabel: "extensionRead",
);
const extensionAsked = Event<void>(debugLabel: "extensionAsked");

final systemExtension = Store<ExtensionState?>.accum((ctx) {
  if (!Platform.isMacOS) {
    return null;
  }
  ctx
    ..on(extensionAsked, (_) async* {
      try {
        extensionRead(ctx, (state: await tunnel(ctx).extension()));
      } on Object catch (error) {
        note(
          ctx,
          "follow",
          "reading the network extension: ${described(error)}",
        );
      }
    }, concurrency: Concurrency.drop)
    ..on(statusAsked, (_) async* {
      extensionAsked(ctx);
    })
    ..on(systemRead, (_) async* {
      extensionAsked(ctx);
    })
    ..on(deviceWoke, (_) async* {
      extensionAsked(ctx);
    })
    ..on(extensionRead, (read) async* {
      yield read.state;
    });
  extensionAsked(ctx);
  return null;
}, debugLabel: "systemExtension");
