import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island_tunnel/island_tunnel.dart";

const deviceWoke = Event<void>(debugLabel: "deviceWoke");
const logWritten = Event<void>(debugLabel: "logWritten");
const systemRead = Event<({TunnelState? state})>(debugLabel: "systemRead");
const sampleAsked = Event<void>(debugLabel: "sampleAsked");

final linkSampler = Store<bool>.accum((ctx) {
  Timer? sampling;
  var heard = <String, int>{};
  var first = true;
  String? running;
  Future<void> sample() async {
    switch (await tunnel(ctx).handshakes()) {
      case final Map<String, int> read:
        heard = Map.of(read);
        handshakesRead(ctx, read);
      case null:
        handshakesMissed(ctx);
    }
    final digest = await tunnel(ctx).running();
    if (first || digest != running) {
      first = false;
      running = digest;
      tunnelRead(ctx, (digest: digest));
    }
  }

  void pushed(TunnelEvent event) {
    switch (event) {
      case TunnelStateChanged(:final state):
        systemRead(ctx, (state: state));
        sampleAsked(ctx);
      case LinkChanged(:final publicKey, :final handshake):
        heard = {...heard, publicKey: handshake};
        handshakesRead(ctx, Map.unmodifiable(heard));
      case DeviceWoke():
        deviceWoke(ctx);
      case LogWritten():
        logWritten(ctx);
    }
  }

  StreamSubscription<TunnelEvent>? events;
  ctx
    ..on(ctx.dispose, (_) async* {
      sampling?.cancel();
      await events?.cancel();
    })
    ..on(active, (on) async* {
      sampling?.cancel();
      sampling = null;
      first = true;
      if (!on) {
        return;
      }
      if (!ctx.current) {
        // Clock 1 of docs/reactive.md, reading WireGuard: until this
        // platform's tunnel pushes its own transitions on island/events, this
        // is the one place the app reads it, and nothing else waits on time.
        sampling = Timer.periodic(
          const Duration(seconds: 5),
          (_) => sampleAsked(ctx),
        );
      }
      sampleAsked(ctx);
    })
    ..on(sampleAsked, (_) async* {
      if (ctx.read(active)) {
        await sample();
      }
    }, concurrency: Concurrency.drop)
    ..on(pushesRead, (pushes) async* {
      if (pushes) {
        await events?.cancel();
        events = tunnel(ctx).events().listen(pushed);
        sampling?.cancel();
        sampling = null;
      }
      yield pushes;
    });
  unawaited(tunnel(ctx).pushes().then((pushes) => pushesRead(ctx, pushes)));
  return false;
}, debugLabel: "linkSampler");

const pushesRead = Event<bool>(debugLabel: "pushesRead");
