import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/gen/island/v1/island.pb.dart";

part "invitation.freezed.dart";

@freezed
sealed class Invitation with _$Invitation {
  const factory Invitation.code(String code) = InvitationCode;

  const factory Invitation.pin(String pin) = InvitationPin;

  const Invitation._();

  static const scheme = "island";

  static Invitation? scanned(String text) {
    final uri = Uri.tryParse(text.trim());
    final code = uri?.queryParameters["code"];
    return uri != null &&
            uri.scheme == scheme &&
            uri.path == "enrol" &&
            code != null &&
            code.isNotEmpty
        ? Invitation.code(code)
        : null;
  }

  static Invitation? typed(String text) {
    final pin = text.trim();
    return RegExp(r"^\d{4}$").hasMatch(pin) ? Invitation.pin(pin) : null;
  }

  static String payload(String code) => Uri(
    scheme: scheme,
    path: "enrol",
    queryParameters: {"code": code},
  ).toString();

  EnrolSecrets request({required String name, required String publicKey}) {
    final request = EnrolSecrets(name: name, publicKey: publicKey);
    switch (this) {
      case InvitationCode(:final code):
        request.code = code;
      case InvitationPin(:final pin):
        request.pin = pin;
    }
    return request;
  }
}
