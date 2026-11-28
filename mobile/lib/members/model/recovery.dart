import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";

part "recovery.freezed.dart";

@freezed
sealed class Recovery with _$Recovery {
  const factory Recovery.idle() = RecoveryIdle;

  const factory Recovery.shown(IList<String> words) = RecoveryShown;

  const factory Recovery.saving(IList<String> words) = RecoverySaving;

  const factory Recovery.failed({
    required IList<String> words,
    required String detail,
  }) = RecoveryFailed;

  const factory Recovery.done({required bool trusting, required String check}) =
      RecoveryDone;
}

@freezed
sealed class Recovering with _$Recovering {
  const factory Recovering.idle() = RecoveringIdle;

  const factory Recovering.working() = RecoveringWorking;

  const factory Recovering.wrong(String problem, {String? detail}) =
      RecoveringWrong;

  const factory Recovering.done() = RecoveringDone;
}
