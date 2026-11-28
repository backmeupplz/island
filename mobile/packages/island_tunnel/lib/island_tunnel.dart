import "dart:typed_data";

import "package:flutter/services.dart";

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

final class IslandTunnel {
  const IslandTunnel();

  static const _channel = MethodChannel("island/tunnel");

  Future<KeyPair> keyPair() async {
    final pair = await _channel.invokeMapMethod<String, String>("keyPair");
    return KeyPair(private: pair!["private"]!, public: pair["public"]!);
  }

  Future<String> publicKey(String private) async =>
      (await _channel.invokeMethod<String>("publicKey", private))!;

  Future<Uint8List> x25519(String private, String peer) async => (await _channel
      .invokeMethod<Uint8List>("x25519", {"private": private, "peer": peer}))!;

  Future<KemKeyPair> kemKeyPair() async {
    final pair = await _channel.invokeMapMethod<String, Object>("kemKeyPair");
    return KemKeyPair(
      handle: pair!["handle"]! as int,
      public: pair["public"]! as Uint8List,
    );
  }

  Future<Uint8List> kemDecapsulate(int handle, Uint8List ciphertext) async =>
      (await _channel.invokeMethod<Uint8List>("kemDecapsulate", {
        "handle": handle,
        "ciphertext": ciphertext,
      }))!;

  Future<Encapsulation> kemEncapsulate(Uint8List public) async {
    final made = await _channel.invokeMapMethod<String, Object>(
      "kemEncapsulate",
      public,
    );
    return Encapsulation(
      ciphertext: made!["ciphertext"]! as Uint8List,
      secret: made["secret"]! as Uint8List,
    );
  }

  Future<LockPublic?> lockPublic() async =>
      _lock(await _channel.invokeMapMethod<String, Object>("lockPublic"));

  Future<LockPublic> lockCreate() async =>
      _lock(await _channel.invokeMapMethod<String, Object>("lockCreate"))!;

  Future<LockSignature> lockSign(Uint8List message, String reason) async {
    final signed = await _channel.invokeMapMethod<String, Object>("lockSign", {
      "message": message,
      "reason": reason,
    });
    return LockSignature(
      ed25519: signed!["ed25519"]! as Uint8List,
      mlDsa: signed["mlDsa"]! as Uint8List,
    );
  }

  Future<LockPublic> lockPublicFromSeeds(Uint8List seeds) async => _lock(
    await _channel.invokeMapMethod<String, Object>(
      "lockPublicFromSeeds",
      seeds,
    ),
  )!;

  Future<LockSignature> lockSignWithSeeds(
    Uint8List seeds,
    Uint8List message,
  ) async {
    final signed = await _channel.invokeMapMethod<String, Object>(
      "lockSignWithSeeds",
      {"seeds": seeds, "message": message},
    );
    return LockSignature(
      ed25519: signed!["ed25519"]! as Uint8List,
      mlDsa: signed["mlDsa"]! as Uint8List,
    );
  }

  Future<void> copySecret(String text, Duration clearAfter) =>
      _channel.invokeMethod<void>("copySecret", {
        "text": text,
        "seconds": clearAfter.inSeconds,
      });

  Future<bool> lockVerify({
    required Uint8List ed25519Public,
    required Uint8List mlDsaPublic,
    required Uint8List message,
    required Uint8List ed25519Signature,
    required Uint8List mlDsaSignature,
  }) async =>
      await _channel.invokeMethod<bool>("lockVerify", {
        "ed25519Public": ed25519Public,
        "mlDsaPublic": mlDsaPublic,
        "message": message,
        "ed25519Signature": ed25519Signature,
        "mlDsaSignature": mlDsaSignature,
      }) ??
      false;

  static LockPublic? _lock(Map<String, Object>? found) => found == null
      ? null
      : LockPublic(
          ed25519: found["ed25519"]! as Uint8List,
          mlDsa: found["mlDsa"]! as Uint8List,
        );

  Future<bool> prepare() async =>
      await _channel.invokeMethod<bool>("prepare") ?? false;

  Future<void> apply(String config, {String? edge}) =>
      _channel.invokeMethod<void>("apply", {
        "config": config,
        if (edge != null) "edge": edge,
      });

  Future<void> down() => _channel.invokeMethod<void>("down");

  Future<String?> running() => _channel
      .invokeMethod<String>("running")
      .timeout(answerWithin, onTimeout: () => null);

  Future<Map<String, int>> handshakes() async =>
      await _channel
          .invokeMapMethod<String, int>("handshakes")
          .timeout(answerWithin, onTimeout: () => const {}) ??
      const {};

  static const answerWithin = Duration(seconds: 10);
}
