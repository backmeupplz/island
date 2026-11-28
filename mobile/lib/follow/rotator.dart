import "dart:typed_data";

import "package:fixnum/fixnum.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/model/rotation.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/keys.dart";
import "package:island_tunnel/island_tunnel.dart";

final class Rotator {
  const Rotator(this.tunnel);

  final IslandTunnel tunnel;

  static const _confirmFor = Duration(seconds: 60);

  static const _transient = {
    StatusCode.unavailable,
    StatusCode.deadlineExceeded,
    StatusCode.unknown,
    StatusCode.cancelled,
  };

  Future<Rotated> rotate(
    Deployment at,
    String base,
    Future<void> Function(String next) aside,
  ) async {
    final channel = Edge.island(at);
    try {
      final client = Edge.client(
        channel,
        base,
        CallOptions(timeout: const Duration(seconds: 15)),
      );
      final kem = await tunnel.kemKeyPair();
      final response = await client.rotate(
        RotateRequest(kemPublicKey: kem.public),
      );
      final secret = await tunnel.kemDecapsulate(
        kem.handle,
        Uint8List.fromList(response.kemCiphertext),
      );
      final next = secret.rotatedFrom(base);
      await aside(next);
      return await _confirm(
        client,
        response.rotation,
        next,
        DateTime.now().add(_confirmFor),
      );
    } finally {
      await channel.shutdown();
    }
  }

  Future<Rotated> _confirm(
    IslandClient client,
    Int64 rotation,
    String next,
    DateTime deadline,
  ) async {
    try {
      await client.confirm(ConfirmRequest(rotation: rotation));
      return Rotated.confirmed(next);
    } on GrpcError catch (error) {
      if (!_transient.contains(error.code)) {
        return const Rotated.refused();
      }
      if (DateTime.now().isAfter(deadline)) {
        return Rotated.unanswered(next);
      }
      await Future<void>.delayed(const Duration(seconds: 3));
      return _confirm(client, rotation, next, deadline);
    }
  }
}
