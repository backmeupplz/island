import "dart:convert";
import "dart:math";
import "dart:typed_data";

import "package:crypto/crypto.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";

part "phrase.freezed.dart";

@freezed
sealed class PhraseRead with _$PhraseRead {
  const factory PhraseRead.entropy(Uint8List entropy) = PhraseEntropy;

  const factory PhraseRead.count(int words) = PhraseCount;

  const factory PhraseRead.unknown(String word) = PhraseUnknown;

  const factory PhraseRead.checksum() = PhraseChecksum;
}

extension Bip39 on IList<String> {
  static const words = 24;
  static const bytes = 32;

  IList<String> phrase(Uint8List entropy) {
    final bits = _number(entropy) << 8 | BigInt.from(entropy._checksum);
    return [
      for (var at = 0; at < words; at++)
        this[((bits >> (11 * (words - 1 - at))) & BigInt.from(2047)).toInt()],
    ].toIList();
  }

  PhraseRead read(String typed) {
    final given = typed
        .toLowerCase()
        .split(RegExp(r"\s+"))
        .where((word) => word.isNotEmpty)
        .toList();
    if (given.length != words) {
      return PhraseRead.count(given.length);
    }
    var bits = BigInt.zero;
    for (final word in given) {
      final index = indexOf(word);
      if (index < 0) {
        return PhraseRead.unknown(word);
      }
      bits = bits << 11 | BigInt.from(index);
    }
    final entropy = _bytes(bits >> 8);
    return BigInt.from(entropy._checksum) == bits & BigInt.from(255)
        ? PhraseRead.entropy(entropy)
        : const PhraseRead.checksum();
  }

  static Uint8List fresh() {
    final random = Random.secure();
    return Uint8List.fromList(List.generate(bytes, (_) => random.nextInt(256)));
  }

  static BigInt _number(List<int> bytes) =>
      bytes.fold(BigInt.zero, (total, byte) => total << 8 | BigInt.from(byte));

  static Uint8List _bytes(BigInt value) => Uint8List.fromList([
    for (var at = 0; at < bytes; at++)
      (value >> (8 * (bytes - 1 - at))).toUnsigned(8).toInt(),
  ]);
}

extension RecoverySeeds on Uint8List {
  static final _salt = utf8.encode("island/v1 recovery");
  static final _info = utf8.encode("lock keys");

  Uint8List get recoverySeeds {
    final key = Hmac(sha256, _salt).convert(this).bytes;
    final first = Hmac(sha256, key).convert([..._info, 1]).bytes;
    final second = Hmac(sha256, key).convert([...first, ..._info, 2]).bytes;
    return Uint8List.fromList([...first, ...second]);
  }

  int get _checksum => sha256.convert(this).bytes.first;

  void wipe() => fillRange(0, length, 0);
}
