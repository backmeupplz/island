import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/gen/island/v1/island.pb.dart";

part "held.freezed.dart";

@freezed
sealed class Held with _$Held {
  const factory Held.unread() = HeldUnread;

  const factory Held.none() = HeldNone;

  const factory Held.member({
    required String privateKey,
    required Membership membership,
    required String edgeBase,
  }) = HeldMember;
}
