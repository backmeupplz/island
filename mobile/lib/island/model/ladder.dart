import "dart:io";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";

part "ladder.freezed.dart";

@freezed
abstract class Ladder with _$Ladder {
  const factory Ladder({required IList<String> tries, required String rest}) =
      _Ladder;

  const Ladder._();

  static const most = 8;

  static Ladder? of(
    Iterable<String> own,
    String? public,
    Iterable<String> candidates,
  ) {
    final mine = addresses(own);
    final theirs = candidates.where(
      (candidate) => !mine.any(
        (address) => address.address == candidate.endpointHost?.address,
      ),
    );
    bool close(String candidate) => reaches(mine, candidate);
    final tries = {
      ...theirs.where(close),
      ?public,
      ...theirs.where((candidate) => !close(candidate)),
    }.toIList();
    return tries.isEmpty
        ? null
        : Ladder(tries: tries, rest: public ?? tries.first);
  }

  static IList<InternetAddress> addresses(Iterable<String> own) =>
      own.map(InternetAddress.tryParse).nonNulls.toIList();

  static bool reaches(Iterable<InternetAddress> mine, String endpoint) =>
      switch (endpoint.endpointHost) {
        final InternetAddress host => mine.any((address) => address.near(host)),
        null => false,
      };

  static IList<String> accepted(String subnet, Iterable<String> candidates) {
    final parts = subnet.split("/");
    final island = InternetAddress.tryParse(parts.first);
    final prefix = int.tryParse(parts.last) ?? 24;
    return candidates
        .where((candidate) {
          final host = candidate.endpointHost;
          final port = int.tryParse(candidate.split(":").last) ?? 0;
          return host != null &&
              port > 0 &&
              port <= 65535 &&
              host.local &&
              (island == null || !island.holds(prefix, host));
        })
        .toSet()
        .take(most)
        .toIList();
  }
}

@freezed
abstract class Trial with _$Trial {
  const factory Trial({
    required Ladder ladder,
    required int index,
    required DateTime since,
  }) = _Trial;

  const Trial._();

  static const tryFor = Duration(seconds: 10);

  static const restFor = Duration(minutes: 2);

  static const freshFor = Duration(seconds: 180);

  String get chosen =>
      index < ladder.tries.length ? ladder.tries[index] : ladder.rest;

  static Trial? step(
    DateTime now,
    int handshake,
    Ladder? wanted,
    Trial? previous,
  ) {
    final answered =
        handshake > 0 &&
        now.difference(DateTime.fromMillisecondsSinceEpoch(handshake)) <
            freshFor;
    return switch ((wanted, previous)) {
      (null, _) => null,
      (_, _) when answered => previous,
      (final Ladder ladder, final Trial trial) when trial.ladder == ladder =>
        trial._onward(now),
      (final Ladder ladder, _) => Trial(ladder: ladder, index: 0, since: now),
    };
  }

  Trial _onward(DateTime now) {
    final waited = now.difference(since);
    if (index >= ladder.tries.length) {
      return waited >= restFor ? copyWith(index: 0, since: now) : this;
    }
    return waited >= tryFor ? copyWith(index: index + 1, since: now) : this;
  }
}

extension EndpointHost on String {
  InternetAddress? get endpointHost {
    final at = lastIndexOf(":");
    if (at <= 0) {
      return null;
    }
    final host = substring(0, at);
    return InternetAddress.tryParse(
      host.startsWith("[") && host.endsWith("]")
          ? host.substring(1, host.length - 1)
          : host,
    );
  }

  bool get lan => endpointHost?.private ?? false;
}

extension AddressScope on InternetAddress {
  bool get local => switch (rawAddress) {
    [final first, ...] when type == InternetAddressType.IPv6 =>
      first & 0xfe == 0xfc || first & 0xe0 == 0x20,
    _ => private,
  };

  bool get private => switch (rawAddress) {
    [10, _, _, _] => true,
    [172, final b, _, _] => b & 0xf0 == 16,
    [192, 168, _, _] => true,
    [169, 254, _, _] => true,
    [final first, ...] when type == InternetAddressType.IPv6 =>
      first & 0xfe == 0xfc,
    _ => false,
  };

  bool holds(int prefix, InternetAddress address) {
    if (type != address.type) {
      return false;
    }
    final left = rawAddress;
    final right = address.rawAddress;
    return Iterable<int>.generate(left.length).every((index) {
      final bits = (prefix - index * 8).clamp(0, 8);
      final mask = (0xff << (8 - bits)) & 0xff;
      return left[index] & mask == right[index] & mask;
    });
  }

  bool near(InternetAddress theirs) =>
      holds(type == InternetAddressType.IPv4 ? 24 : 64, theirs);
}
