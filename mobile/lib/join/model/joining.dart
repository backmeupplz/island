import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/join/model/invitation.dart";

part "joining.freezed.dart";

@freezed
abstract class JoinForm with _$JoinForm {
  const factory JoinForm({
    required Invitation invitation,
    required String name,
  }) = _JoinForm;
}

@freezed
sealed class Joining with _$Joining {
  const factory Joining.idle() = JoiningIdle;

  const factory Joining.working() = JoiningWorking;

  const factory Joining.failed(String problem, {String? detail}) =
      JoiningFailed;
}
