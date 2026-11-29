import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";

part "rotation.freezed.dart";

@freezed
abstract class Rotation with _$Rotation {
  const factory Rotation({
    String? fallback,
    DateTime? switched,
    @Default(IListConst<String>([])) IList<String> cycle,
  }) = _Rotation;

  const Rotation._();

  static const every = Duration(minutes: 2);

  static const staleAfter = Duration(seconds: 200);

  static const retries = [5, 10, 20, 40, 60];

  static Duration retryAfter(int failures) =>
      Duration(seconds: retries[failures.clamp(1, retries.length) - 1]);

  bool silent(int handshakeMillis, DateTime now) {
    final since = switched;
    if (fallback == null || since == null) {
      return false;
    }
    final handshake = DateTime.fromMillisecondsSinceEpoch(handshakeMillis);
    return !handshake.isAfter(since) &&
        now.difference(since) >= staleAfter &&
        now.difference(handshake) >= staleAfter;
  }

  bool stale(int handshakeMillis, DateTime now) {
    final since = switched;
    return now.difference(
              DateTime.fromMillisecondsSinceEpoch(handshakeMillis),
            ) >=
            staleAfter &&
        (since == null || now.difference(since) >= staleAfter);
  }

  ({String key, Rotation next}) cycled(
    String current,
    String base,
    DateTime now,
  ) {
    final keys = cycle.isNotEmpty
        ? cycle
        : <String>{current, ?fallback, base}.toIList();
    final at = keys.indexOf(current);
    final key = keys[(at + 1) % keys.length];
    return (key: key, next: copyWith(cycle: keys, switched: now));
  }

  bool heard(int handshakeMillis) {
    final since = switched;
    return fallback != null &&
        since != null &&
        DateTime.fromMillisecondsSinceEpoch(handshakeMillis).isAfter(since);
  }
}

@freezed
sealed class Rotated with _$Rotated {
  const factory Rotated.confirmed(String key) = RotatedConfirmed;

  const factory Rotated.refused() = RotatedRefused;

  const factory Rotated.unanswered(String key) = RotatedUnanswered;
}
