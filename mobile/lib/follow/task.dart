import "package:caffeine/caffeine.dart";
import "package:flutter/widgets.dart";
import "package:flutter_foreground_task/flutter_foreground_task.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/streams.dart";
import "package:island/island/model/status.dart";
import "package:island_tunnel/island_tunnel.dart";

@pragma("vm:entry-point")
void followTask() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.setTaskHandler(FollowTask());
}

class FollowTask extends TaskHandler {
  final _scope = Scope();

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    if (!await const IslandTunnel().wanted()) {
      await const IslandTunnel().log(
        "follow",
        "the background task started (${starter.name}) while island is off: "
            "stopping it",
      );
      await FlutterForegroundTask.stopService();
      return;
    }
    _scope
      ..read(active)
      ..read(streams)
      ..read(applied)
      ..read(kept)
      ..read(rotation)
      ..read(pairing)
      ..read(hubRoster)
      ..read(homeDigest);
    activeSet(_scope, true);
    followStarted(_scope);
  }

  @override
  Future<void> onRepeatEvent(DateTime timestamp) async {
    switch (await _scope.read(tunnel).handshakes()) {
      case final Map<String, int> read:
        handshakesRead(_scope, read);
      case null:
        handshakesMissed(_scope);
    }
    tunnelRead(_scope, (digest: await _scope.read(tunnel).running()));
    final current = _scope.read(plan);
    if (current != null) {
      FlutterForegroundTask.sendDataToMain(
        current.message(
          failure: _scope.read(applied).failure,
          pairing: _scope.read(pairing),
          restart: _scope.read(restart),
        ),
      );
    }
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _scope.dispose();
  }
}
