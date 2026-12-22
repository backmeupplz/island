import "dart:io";
import "dart:typed_data";

import "package:flutter/services.dart";
import "package:island_tunnel/island_tunnel.dart";

final class IslandTunnelLinux extends HelperTunnel {
  const IslandTunnelLinux({this.socket = defaultSocket});

  static const defaultSocket = "/run/island/tunnel.sock";
  static const _helperMissing =
      "The island helper does not answer. Install it with "
      "`sudo island tunneld install`, then log in again so this user is in "
      "the group island.";

  final String socket;

  static void registerWith() {
    IslandTunnel.platform = const IslandTunnelLinux();
  }

  Future<Socket> _connect() => Socket.connect(
    InternetAddress(socket, type: InternetAddressType.unix),
    0,
  );

  static void _send(Socket connection, Uint8List request) => connection
    ..add((ByteData(4)..setUint32(0, request.length)).buffer.asUint8List())
    ..add(request);

  @override
  Future<Uint8List> exchange(Uint8List request) async {
    final Socket connection;
    try {
      connection = await _connect();
    } on SocketException catch (error) {
      throw PlatformException(
        code: HelperTunnel.helperMissing,
        message: _helperMissing,
        details: error.toString(),
      );
    }
    try {
      _send(connection, request);
      await connection.flush();
      await for (final frame in _frames(connection)) {
        return frame;
      }
      throw PlatformException(
        code: "tunnel",
        message: "The island helper closed the connection.",
      );
    } finally {
      connection.destroy();
    }
  }

  @override
  Stream<Uint8List> following(Uint8List request) async* {
    final Socket connection;
    try {
      connection = await _connect();
    } on SocketException {
      return;
    }
    try {
      _send(connection, request);
      await connection.flush();
      yield* _frames(connection);
    } finally {
      connection.destroy();
    }
  }

  static Stream<Uint8List> _frames(Socket connection) async* {
    var buffered = Uint8List(0);
    await for (final chunk in connection) {
      buffered = Uint8List.fromList([...buffered, ...chunk]);
      while (buffered.length >= 4) {
        final size = ByteData.sublistView(buffered, 0, 4).getUint32(0);
        if (buffered.length < 4 + size) {
          break;
        }
        yield Uint8List.sublistView(buffered, 4, 4 + size);
        buffered = Uint8List.sublistView(buffered, 4 + size);
      }
    }
  }
}
