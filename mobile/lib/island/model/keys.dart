import "dart:convert";
import "dart:math";
import "dart:typed_data";

import "package:crypto/crypto.dart";

extension SharedSecret on Uint8List {
  String get enrolledEdge => _derive(const [], "island/v1 enrol edge");

  String pairedFor(String one, String other) {
    final first = one.compareTo(other) < 0 ? one : other;
    final second = first == one ? other : one;
    return _derive(const [], "island/v1 pair $first $second");
  }

  String rotatedFrom(String base) =>
      _derive(base64Decode(base), "island/v1 rotate edge");

  String identityProofKey(String own, String peer) {
    if (every((byte) => byte == 0)) {
      throw const FormatException("not a pair of WireGuard keys");
    }
    final ours = base64Decode(own);
    final theirs = base64Decode(peer);
    final ordered = _before(ours, theirs) ? [ours, theirs] : [theirs, ours];
    return base64Encode(
      _expandBytes(utf8.encode("island/v1 pair proof"), [
        ...ordered.first,
        ...ordered.last,
      ]),
    );
  }

  static bool _before(List<int> left, List<int> right) {
    for (var at = 0; at < left.length && at < right.length; at++) {
      if (left[at] != right[at]) {
        return left[at] < right[at];
      }
    }
    return left.length < right.length;
  }

  Uint8List sealed(String label, List<int> plain) {
    final keys = _sealKeys(label);
    final cipher = _xor(plain, _stream(keys.enc, plain.length));
    return Uint8List.fromList([
      ...cipher,
      ...Hmac(sha256, keys.mac).convert(cipher).bytes,
    ]);
  }

  Uint8List? opened(String label, List<int> sealed) {
    if (sealed.length < 32) {
      return null;
    }
    final keys = _sealKeys(label);
    final cipher = sealed.sublist(0, sealed.length - 32);
    final tag = sealed.sublist(sealed.length - 32);
    return _equal(Hmac(sha256, keys.mac).convert(cipher).bytes, tag)
        ? _xor(cipher, _stream(keys.enc, cipher.length))
        : null;
  }

  ({List<int> enc, List<int> mac}) _sealKeys(String label) => (
    enc: _expand(const [], "$label enc"),
    mac: _expand(const [], "$label mac"),
  );

  static List<int> _stream(List<int> key, int size) => [
    for (var counter = 0; counter * 32 < size; counter++)
      ...Hmac(sha256, key).convert([
        (counter >> 24) & 0xff,
        (counter >> 16) & 0xff,
        (counter >> 8) & 0xff,
        counter & 0xff,
      ]).bytes,
  ].take(size).toList();

  static Uint8List _xor(List<int> left, List<int> right) => Uint8List.fromList([
    for (var at = 0; at < left.length; at++) left[at] ^ right[at],
  ]);

  static bool _equal(List<int> left, List<int> right) =>
      left.length == right.length &&
      Iterable<int>.generate(
            left.length,
            (at) => left[at] ^ right[at],
          ).fold(0, (all, each) => all | each) ==
          0;

  List<int> _expand(List<int> salt, String info) =>
      _expandBytes(salt, utf8.encode(info));

  List<int> _expandBytes(List<int> salt, List<int> info) {
    final key = Hmac(sha256, salt).convert(this).bytes;
    return Hmac(sha256, key).convert([...info, 1]).bytes;
  }

  String _derive(List<int> salt, String info) =>
      base64Encode(_expand(salt, info));
}

extension PairProof on String {
  static List<int> offerBytes(
    String from,
    String to,
    List<int> kemPublic,
    int issued,
  ) => _pairBytes("island/v1 pair offer", [
    utf8.encode(from),
    utf8.encode(to),
    kemPublic,
    utf8.encode("$issued"),
  ]);

  static List<int> answerBytes(
    String from,
    String to,
    List<int> kemPublic,
    List<int> ciphertext,
  ) => _pairBytes("island/v1 pair answer", [
    utf8.encode(from),
    utf8.encode(to),
    kemPublic,
    ciphertext,
  ]);

  static List<int> _pairBytes(String label, List<List<int>> parts) => [
    ...utf8.encode(label),
    for (final part in parts) ...[0, ...part],
  ];

  List<int> pairMac(List<int> bytes) {
    try {
      final key = base64Decode(this);
      return key.length == 32
          ? Hmac(sha256, key).convert(bytes).bytes
          : const [];
    } on FormatException {
      return const [];
    }
  }
}

extension CallTag on String {
  String callValue(String path, int unix) {
    final callKey = Uint8List.fromList(base64Decode(this))
        ._expand(const [], "island/v1 calls");
    final tag = Hmac(sha256, callKey).convert([
      ...utf8.encode("island/v1 call"),
      0,
      ...utf8.encode(path),
      0,
      ...utf8.encode("$unix"),
    ]);
    return "$unix.$tag";
  }
}

extension ThrowawayKey on Random {
  String get throwawayKey =>
      base64Encode(List.generate(32, (_) => nextInt(256)));
}
