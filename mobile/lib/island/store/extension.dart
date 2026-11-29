import "dart:async";
import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island_tunnel/island_tunnel.dart";

const extensionRead = Event<({ExtensionState? state})>(
  debugLabel: "extensionRead",
);

final systemExtension = Store<ExtensionState?>.accum((ctx) {
  if (!Platform.isMacOS) {
    return null;
  }
  var looking = false;
  Future<void> look() async {
    if (looking) {
      return;
    }
    looking = true;
    try {
      extensionRead(ctx, (state: await tunnel(ctx).extension()));
    } on Object catch (error) {
      note(ctx, "follow", "reading the network extension: ${described(error)}");
    } finally {
      looking = false;
    }
  }

  final timer = Timer.periodic(
    const Duration(seconds: 2),
    (_) => unawaited(look()),
  );
  ctx
    ..on(ctx.dispose, (_) async* {
      timer.cancel();
    })
    ..on(extensionRead, (read) async* {
      yield read.state;
    });
  unawaited(look());
  return null;
}, debugLabel: "systemExtension");
