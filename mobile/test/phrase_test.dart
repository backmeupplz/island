import "dart:io";
import "dart:typed_data";

import "package:crypto/crypto.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/lock/model/phrase.dart";
import "package:island/lock/model/roster_check.dart";

void main() {
  final file = File("assets/bip39/english.txt");
  final wordlist = file.readAsLinesSync().toIList();

  Uint8List unhex(String hex) => Uint8List.fromList([
    for (var at = 0; at < hex.length; at += 2)
      int.parse(hex.substring(at, at + 2), radix: 16),
  ]);

  const vectors = [
    (
      "0000000000000000000000000000000000000000000000000000000000000000",
      "abandon abandon abandon abandon abandon abandon abandon "
          "abandon abandon abandon abandon abandon abandon abandon "
          "abandon abandon abandon abandon abandon abandon abandon "
          "abandon abandon art",
      "86c5cf7da1cd5f41fd1230af03d865dfa02e1848d6bd78b54fa48e9b7bc446c5"
          "8349275750420a12219f24abd9562374e408d4fac85c69bda1ab2a9da62ba356",
    ),
    (
      "7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f",
      "legal winner thank year wave sausage worth useful legal "
          "winner thank year wave sausage worth useful legal winner "
          "thank year wave sausage worth title",
      "f3a3def58464d6ea30b6f9a7de99ac0eba0d8e9cdf62dd8af6ddc2a8ec327280"
          "b80d1cbb0d3acdff3dd5768a30f067853a63531f99d5cb2daf4e99719d5dbad1",
    ),
    (
      "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
      "zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo "
          "zoo zoo zoo zoo zoo zoo zoo zoo zoo vote",
      "32dd2d68a96f29cff3933e6495ff9b816237705721e6e7ab804a88d0a6ed348c"
          "4a183f8647ea34e28c09cd7ea2547c2c026017cb1bb870ba38e4ba353da4246b",
    ),
    (
      "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f",
      "abandon amount liar amount expire adjust cage candy arch "
          "gather drum bullet absurd math era live bid rhythm alien "
          "crouch range attend journey unaware",
      "4d6ac43d2a84ba669ef977b1dacf47bd630a89b4529f8352f40c6ac76af0533a"
          "8234ae32b03d34802eadde7e81445836efade98ffd58302db0ce50bfdc72297e",
    ),
  ];

  test("the wordlist is BIP39's English list", () {
    expect(
      sha256.convert(file.readAsBytesSync()).toString(),
      "2f5eed53a4727b4bf8880d8f3f199efc90e58503646d9ff8eff3a2ed3b24dbda",
    );
  });

  test("phrases and seeds match the hub's tools", () {
    for (final (entropy, phrase, seeds) in vectors) {
      expect(wordlist.phrase(unhex(entropy)).join(" "), phrase);
      final read = wordlist.read(phrase);
      expect(read, PhraseRead.entropy(unhex(entropy)));
      expect(unhex(entropy).recoverySeeds.hex, seeds);
    }
  });

  test("a phrase reads back to its entropy, whatever the case or spacing", () {
    final entropy = Bip39.fresh();
    final phrase = wordlist.phrase(entropy);
    expect(
      wordlist.read("  ${phrase.join("\n  ").toUpperCase()} "),
      PhraseRead.entropy(entropy),
    );
  });

  test("a changed word fails the checksum", () {
    final phrase = wordlist.phrase(Bip39.fresh());
    final last = wordlist.indexOf(phrase.last);
    final changed = [...phrase.take(23), wordlist[last ^ 1]].join(" ");
    expect(wordlist.read(changed), const PhraseRead.checksum());
  });

  test("short phrases and strange words are named", () {
    expect(wordlist.read("abandon " * 23), const PhraseRead.count(23));
    expect(
      wordlist.read("${"abandon " * 23}wireguard"),
      const PhraseRead.unknown("wireguard"),
    );
  });
}
