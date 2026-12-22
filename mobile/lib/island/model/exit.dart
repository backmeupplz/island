import "dart:io";
import "dart:typed_data";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";

part "exit.freezed.dart";
part "exit.g.dart";

/// An exit home offers this member, from the directory home signs.
@freezed
abstract class OfferedExit with _$OfferedExit {
  const factory OfferedExit({
    required String address,
    required String name,
    @Default("") String resolver,
    @Default(false) bool throughHome,
  }) = _OfferedExit;

  const OfferedExit._();

  String get shown => name.isEmpty ? address : name;

  factory OfferedExit.fromJson(Map<String, Object?> json) =>
      _$OfferedExitFromJson(json);
}

/// The exit this device's owner chose, kept here with what holding it takes
/// while home is silent: the exit as home last offered it, whether the network
/// the device is on stays reachable, and the edge's public addresses, which
/// stay outside so a device can rejoin when no link works.
@freezed
abstract class ChosenExit with _$ChosenExit {
  const factory ChosenExit({
    required OfferedExit offered,
    @Default(false) bool lan,
    @Default(IListConst<String>([])) IList<String> edge,
  }) = _ChosenExit;

  const ChosenExit._();

  factory ChosenExit.fromJson(Map<String, Object?> json) =>
      _$ChosenExitFromJson(json);

  /// The peer that carries an exit nobody can reach: the SHA-256 of
  /// `island/v1 nowhere`, so nobody holds its private key, and it has no
  /// endpoint. What is routed to it goes nowhere, rather than around the
  /// tunnel.
  static const nowhere = "vN3U1Um+JwDeJUov2TpXKT37TaKTB1bBHToWjTUZMwk=";

  /// What the owner may leave to the network the device is on: private,
  /// link-local and multicast ranges, never a public one.
  static const _network = [
    "10.0.0.0/8",
    "169.254.0.0/16",
    "172.16.0.0/12",
    "192.168.0.0/16",
    "224.0.0.0/4",
    "fc00::/7",
    "fe80::/10",
    "ff00::/8",
  ];

  /// Everything but the edge's addresses and, with [lan], the network's own
  /// ranges; and [resolver] whatever those hold.
  IList<String> internet(String resolver) {
    final outside = [
      for (final address in edge) ?_Net.of(address),
      if (lan) ..._network.map(_Net.of).nonNulls,
    ];
    final inside = [
      for (final all in ["0.0.0.0/0", "::/0"]) ...?_Net.of(all)?.but(outside),
    ];
    final asked = _Net.of(resolver);
    return [
      ...inside,
      if (asked != null && !inside.any((net) => net.holds(asked))) asked,
    ].map((net) => net.shown).toIList();
  }

  static bool holds(String wide, String narrow) =>
      switch ((_Net.of(wide), _Net.of(narrow))) {
        (final _Net outer, final _Net inner) => outer.holds(inner),
        _ => false,
      };
}

class _Net {
  const _Net(this.address, this.prefix);

  static _Net? of(String text) {
    final [host, ...rest] = text.split("/");
    final address = InternetAddress.tryParse(host)?.rawAddress;
    return address == null
        ? null
        : _Net(
            address,
            rest.isEmpty ? address.length * 8 : int.parse(rest.first),
          );
  }

  final Uint8List address;
  final int prefix;

  bool _bit(int at) => address[at >> 3] & (0x80 >> (at & 7)) != 0;

  bool holds(_Net other) =>
      address.length == other.address.length &&
      prefix <= other.prefix &&
      Iterable<int>.generate(prefix).every((at) => _bit(at) == other._bit(at));

  /// The fewest networks that cover this one but [holes].
  Iterable<_Net> but(List<_Net> holes) {
    if (holes.any((hole) => hole.holds(this))) {
      return const [];
    }
    if (!holes.any(holds)) {
      return [this];
    }
    final high = Uint8List.fromList(address);
    high[prefix >> 3] |= 0x80 >> (prefix & 7);
    return [
      ..._Net(address, prefix + 1).but(holes),
      ..._Net(high, prefix + 1).but(holes),
    ];
  }

  String get shown =>
      "${InternetAddress.fromRawAddress(address).address}/$prefix";
}
