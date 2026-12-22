import "dart:typed_data";

import "package:flutter/services.dart";
import "package:island_tunnel/island_tunnel.dart";

/// The plugin holds the helper's pipe, as Dart cannot open one.
final class IslandTunnelWindows extends HelperTunnel {
  const IslandTunnelWindows();

  static const _helper = MethodChannel("island/helper");
  static const _following = EventChannel("island/helper/following");
  static const _helperMissing =
      "The island helper does not answer. Install it: run "
      "`island-helper.exe install` as an administrator, in the folder this "
      "app is in.";

  static void registerWith() {
    IslandTunnel.platform = const IslandTunnelWindows();
  }

  @override
  Future<Uint8List> exchange(Uint8List request) async {
    try {
      return (await _helper.invokeMethod<Uint8List>("exchange", request))!;
    } on PlatformException catch (error) {
      if (error.code != HelperTunnel.helperMissing) {
        rethrow;
      }
      throw PlatformException(
        code: error.code,
        message: _helperMissing,
        details: error.message,
      );
    }
  }

  @override
  Stream<Uint8List> following(Uint8List request) => _following
      .receiveBroadcastStream(request)
      .map((frame) => frame as Uint8List);
}
