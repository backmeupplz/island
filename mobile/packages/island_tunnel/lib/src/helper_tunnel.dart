import "dart:async";
import "dart:convert";
import "dart:typed_data";

import "package:flutter/services.dart";
import "package:island_tunnel/island_tunnel.dart";

/// A platform whose tunnel, keys and secrets a helper with the system's rights
/// keeps, asked in JSON: `island tunneld` on Linux, `island-helper` on Windows.
abstract base class HelperTunnel
    implements TunnelPlatform, TunnelSystem, TunnelNetwork, TunnelEvents {
  const HelperTunnel();

  static const helperMissing = "nohelper";
  static const _clipboard = MethodChannel("island/clipboard");
  static const _network = EventChannel("island/network");

  /// The helper's reply to one request, or a [PlatformException] with
  /// [helperMissing] when no helper answers.
  Future<Uint8List> exchange(Uint8List request);

  /// Everything the helper says after a request, until it or the listener
  /// closes the connection; nothing when no helper answers.
  Stream<Uint8List> following(Uint8List request);

  @override
  Stream<List<String>> networkChanges() =>
      _network.receiveBroadcastStream().map(
        (addresses) =>
            (addresses as List<Object?>).whereType<String>().toList(),
      );

  Future<Map<String, Object?>> _call(
    String call, [
    Map<String, Object?> fields = const {},
  ]) async {
    final request = utf8.encode(jsonEncode({"call": call, ...fields}));
    final reply = jsonDecode(
      utf8.decode(await exchange(request)),
    ) as Map<String, Object?>;
    if (reply["reply"] == "error") {
      throw PlatformException(
        code: reply["code"] as String? ?? "tunnel",
        message: reply["message"] as String?,
      );
    }
    return reply;
  }

  static String _encoded(Uint8List bytes) => base64Encode(bytes);

  static Uint8List _bytes(Object? value) => base64Decode(value! as String);

  static LockPublic _lock(Map<String, Object?> found) => LockPublic(
    ed25519: _bytes(found["ed25519"]),
    mlDsa: _bytes(found["mlDsa"]),
  );

  static LockSignature _signature(Map<String, Object?> found) => LockSignature(
    ed25519: _bytes(found["ed25519"]),
    mlDsa: _bytes(found["mlDsa"]),
  );

  @override
  Future<KeyPair> keyPair() async {
    final made = await _call("keyPair");
    return KeyPair(
      private: made["private"]! as String,
      public: made["public"]! as String,
    );
  }

  @override
  Future<String> publicKey(String private) async =>
      (await _call("publicKey", {"private": private}))["public"]! as String;

  @override
  Future<Uint8List> x25519(String private, String peer) async => _bytes(
    (await _call("x25519", {"private": private, "peer": peer}))["shared"],
  );

  @override
  Future<KemKeyPair> kemKeyPair() async {
    final made = await _call("kemKeyPair");
    return KemKeyPair(
      handle: made["handle"]! as int,
      public: _bytes(made["public"]),
    );
  }

  @override
  Future<Uint8List> kemDecapsulate(int handle, Uint8List ciphertext) async =>
      _bytes(
        (await _call("kemDecapsulate", {
          "handle": handle,
          "ciphertext": _encoded(ciphertext),
        }))["secret"],
      );

  @override
  Future<Encapsulation> kemEncapsulate(Uint8List public) async {
    final sealed = await _call("kemEncapsulate", {"public": _encoded(public)});
    return Encapsulation(
      ciphertext: _bytes(sealed["ciphertext"]),
      secret: _bytes(sealed["secret"]),
    );
  }

  @override
  Future<LockPublic?> lockPublic() async {
    final found = (await _call("lockPublic"))["lock"];
    return found == null ? null : _lock(found as Map<String, Object?>);
  }

  @override
  Future<LockPublic> lockCreate() async =>
      _lock((await _call("lockCreate"))["lock"]! as Map<String, Object?>);

  @override
  Future<LockSignature> lockSign(Uint8List message, String reason) async =>
      _signature(
        await _call("lockSign", {
          "message": _encoded(message),
          "reason": reason,
        }),
      );

  @override
  Future<LockPublic> lockPublicFromSeeds(Uint8List seeds) async {
    try {
      return _lock(
        (await _call("lockPublicFromSeeds", {
              "seeds": _encoded(seeds),
            }))["lock"]!
            as Map<String, Object?>,
      );
    } finally {
      seeds.fillRange(0, seeds.length, 0);
    }
  }

  @override
  Future<LockSignature> lockSignWithSeeds(
    Uint8List seeds,
    Uint8List message,
  ) async {
    try {
      return _signature(
        await _call("lockSignWithSeeds", {
          "seeds": _encoded(seeds),
          "message": _encoded(message),
        }),
      );
    } finally {
      seeds.fillRange(0, seeds.length, 0);
    }
  }

  @override
  Future<void> copySecret(String text, Duration clearAfter) =>
      _clipboard.invokeMethod<void>("copySecret", {
        "text": text,
        "seconds": clearAfter.inSeconds,
      });

  @override
  Future<bool> lockVerify({
    required Uint8List ed25519Public,
    required Uint8List mlDsaPublic,
    required Uint8List message,
    required Uint8List ed25519Signature,
    required Uint8List mlDsaSignature,
  }) async =>
      (await _call("lockVerify", {
        "ed25519Public": _encoded(ed25519Public),
        "mlDsaPublic": _encoded(mlDsaPublic),
        "message": _encoded(message),
        "ed25519Signature": _encoded(ed25519Signature),
        "mlDsaSignature": _encoded(mlDsaSignature),
      }))["valid"] ==
      true;

  Future<String?> secretRead(String key) async =>
      (await _call("secretRead", {"key": key}))["value"] as String?;

  Future<void> secretWrite(String key, String value) =>
      _call("secretWrite", {"key": key, "value": value});

  Future<void> secretDelete(String key) => _call("secretDelete", {"key": key});

  @override
  Future<bool> prepare() async => true;

  @override
  Future<void> apply(String config, {String? edge}) =>
      applyChosen(config, edge: edge);

  @override
  Future<bool> applyChosen(String config, {String? edge}) async =>
      (await _call("apply", {"config": config, "edge": edge}))["started"] !=
      false;

  @override
  Future<bool> wanted() async {
    try {
      return (await _call("wanted"))["on"] != false;
    } on PlatformException catch (error) {
      if (error.code == helperMissing) {
        return true;
      }
      rethrow;
    }
  }

  @override
  Future<void> setWanted({required bool on}) => _call("setWanted", {"on": on});

  @override
  Future<TunnelState?> state() async {
    try {
      return TunnelState.named((await _call("state"))["state"] as String?);
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> log(String category, String message, {bool error = false}) =>
      _call("log", {"category": category, "message": message, "error": error});

  @override
  Future<String?> lastError() async {
    try {
      return (await _call("lastError"))["error"] as String?;
    } on PlatformException catch (error) {
      return error.code == helperMissing ? error.message : null;
    }
  }

  @override
  Future<String> readLog() async {
    try {
      return (await _call("readLog"))["text"] as String? ?? "";
    } on PlatformException {
      return "";
    }
  }

  @override
  Future<void> down() async {
    try {
      await _call("down");
    } on PlatformException catch (error) {
      if (error.code != helperMissing) {
        rethrow;
      }
    }
  }

  @override
  Future<String?> running() async {
    try {
      return (await _call("running"))["digest"] as String?;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<Map<String, int>> handshakes() async {
    try {
      final seen = (await _call("handshakes"))["handshakes"]! as Map;
      return {
        for (final MapEntry(:key, :value) in seen.entries)
          key as String: value as int,
      };
    } on PlatformException {
      return const {};
    }
  }

  // The helper's `watch` call: true once it answers `watching`, false on an
  // error reply (an older helper) or when the helper is missing.
  @override
  Future<bool> pushes() async {
    try {
      return (await _call("watch"))["reply"] == "watching";
    } on PlatformException {
      return false;
    }
  }

  // The frames after the `watching` reply, each one TunnelEvent; the helper
  // replays the state and every link at once. The stream ends when the helper
  // closes the connection, and cancelling it closes the connection.
  @override
  Stream<TunnelEvent> events() {
    // No async*: cancelling one waits for the next frame.
    bool? watching;
    return following(utf8.encode(jsonEncode({"call": "watch"})))
        .map(_decoded)
        .where((message) => message != null)
        .takeWhile(
          (message) => watching ??=
              message is Map<String, Object?> && message["reply"] == "watching",
        )
        .skip(1)
        .map(TunnelEvent.decoded)
        .expand(
          (event) => switch (event) {
            // The helper sends a handshake in Unix seconds; the app's events
            // carry milliseconds, as the helper's handshakes reply does.
            LinkChanged(:final publicKey, :final handshake) => [
              LinkChanged(publicKey, handshake * 1000),
            ],
            null => const [],
            _ => [event],
          },
        );
  }

  static Object? _decoded(Uint8List frame) {
    try {
      return jsonDecode(utf8.decode(frame));
    } on FormatException {
      return null;
    }
  }
}
