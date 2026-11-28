import "dart:typed_data";

import "package:island_tunnel/src/channel_tunnel.dart";

export "package:island_tunnel/src/linux_scanner.dart" show IslandScanner;
export "package:island_tunnel/src/linux_tunnel.dart" show IslandTunnelLinux;

final class KeyPair {
  const KeyPair({required this.private, required this.public});

  final String private;
  final String public;
}

final class KemKeyPair {
  const KemKeyPair({required this.handle, required this.public});

  final int handle;
  final Uint8List public;
}

final class LockPublic {
  const LockPublic({required this.ed25519, required this.mlDsa});

  final Uint8List ed25519;
  final Uint8List mlDsa;
}

final class LockSignature {
  const LockSignature({required this.ed25519, required this.mlDsa});

  final Uint8List ed25519;
  final Uint8List mlDsa;
}

final class Encapsulation {
  const Encapsulation({required this.ciphertext, required this.secret});

  final Uint8List ciphertext;
  final Uint8List secret;
}

abstract interface class TunnelPlatform {
  Future<KeyPair> keyPair();

  Future<String> publicKey(String private);

  Future<Uint8List> x25519(String private, String peer);

  Future<KemKeyPair> kemKeyPair();

  Future<Uint8List> kemDecapsulate(int handle, Uint8List ciphertext);

  Future<Encapsulation> kemEncapsulate(Uint8List public);

  Future<LockPublic?> lockPublic();

  Future<LockPublic> lockCreate();

  Future<LockSignature> lockSign(Uint8List message, String reason);

  Future<LockPublic> lockPublicFromSeeds(Uint8List seeds);

  Future<LockSignature> lockSignWithSeeds(Uint8List seeds, Uint8List message);

  Future<void> copySecret(String text, Duration clearAfter);

  Future<bool> lockVerify({
    required Uint8List ed25519Public,
    required Uint8List mlDsaPublic,
    required Uint8List message,
    required Uint8List ed25519Signature,
    required Uint8List mlDsaSignature,
  });

  Future<bool> prepare();

  Future<void> apply(String config, {String? edge});

  Future<void> down();

  Future<String?> running();

  Future<Map<String, int>> handshakes();
}

final class IslandTunnel {
  const IslandTunnel();

  static TunnelPlatform platform = const ChannelTunnel();

  Future<KeyPair> keyPair() => platform.keyPair();

  Future<String> publicKey(String private) => platform.publicKey(private);

  Future<Uint8List> x25519(String private, String peer) =>
      platform.x25519(private, peer);

  Future<KemKeyPair> kemKeyPair() => platform.kemKeyPair();

  Future<Uint8List> kemDecapsulate(int handle, Uint8List ciphertext) =>
      platform.kemDecapsulate(handle, ciphertext);

  Future<Encapsulation> kemEncapsulate(Uint8List public) =>
      platform.kemEncapsulate(public);

  Future<LockPublic?> lockPublic() => platform.lockPublic();

  Future<LockPublic> lockCreate() => platform.lockCreate();

  Future<LockSignature> lockSign(Uint8List message, String reason) =>
      platform.lockSign(message, reason);

  Future<LockPublic> lockPublicFromSeeds(Uint8List seeds) =>
      platform.lockPublicFromSeeds(seeds);

  Future<LockSignature> lockSignWithSeeds(Uint8List seeds, Uint8List message) =>
      platform.lockSignWithSeeds(seeds, message);

  Future<void> copySecret(String text, Duration clearAfter) =>
      platform.copySecret(text, clearAfter);

  Future<bool> lockVerify({
    required Uint8List ed25519Public,
    required Uint8List mlDsaPublic,
    required Uint8List message,
    required Uint8List ed25519Signature,
    required Uint8List mlDsaSignature,
  }) => platform.lockVerify(
    ed25519Public: ed25519Public,
    mlDsaPublic: mlDsaPublic,
    message: message,
    ed25519Signature: ed25519Signature,
    mlDsaSignature: mlDsaSignature,
  );

  Future<bool> prepare() => platform.prepare();

  Future<void> apply(String config, {String? edge}) =>
      platform.apply(config, edge: edge);

  Future<void> down() => platform.down();

  Future<String?> running() =>
      platform.running().timeout(answerWithin, onTimeout: () => null);

  Future<Map<String, int>> handshakes() =>
      platform.handshakes().timeout(answerWithin, onTimeout: () => const {});

  static const answerWithin = Duration(seconds: 10);
}
