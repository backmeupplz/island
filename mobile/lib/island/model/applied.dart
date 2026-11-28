import "package:freezed_annotation/freezed_annotation.dart";

part "applied.freezed.dart";

@freezed
abstract class Applied with _$Applied {
  const factory Applied({String? config, String? failure}) = _Applied;

  static const silentFor = Duration(minutes: 5);

  static const oneSilentFor = Duration(minutes: 15);

  static const restartEvery = Duration(minutes: 10);
}
