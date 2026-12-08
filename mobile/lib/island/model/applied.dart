import "package:freezed_annotation/freezed_annotation.dart";

part "applied.freezed.dart";

@freezed
abstract class Applied with _$Applied {
  const factory Applied({String? config, String? failure}) = _Applied;

  static const silentBackstop = Duration(minutes: 10);

  static const retryBackstop = Duration(minutes: 1);
}
