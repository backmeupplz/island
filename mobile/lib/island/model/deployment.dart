import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";

part "deployment.freezed.dart";
part "deployment.g.dart";

@freezed
abstract class LockPin with _$LockPin {
  const factory LockPin({
    required String name,
    required String ed25519,
    required String mlDsa,
    @Default(false) bool recovery,
  }) = _LockPin;

  factory LockPin.fromJson(Map<String, Object?> json) =>
      _$LockPinFromJson(json);
}

@freezed
abstract class HubSigning with _$HubSigning {
  const factory HubSigning({required String ed25519, required String mlDsa}) =
      _HubSigning;

  factory HubSigning.fromJson(Map<String, Object?> json) =>
      _$HubSigningFromJson(json);
}

@freezed
abstract class MachinePin with _$MachinePin {
  const factory MachinePin({
    required String address,
    required String publicKey,
    @Default("") String name,
  }) = _MachinePin;

  factory MachinePin.fromJson(Map<String, Object?> json) =>
      _$MachinePinFromJson(json);
}

@freezed
abstract class Deployment with _$Deployment {
  const factory Deployment({
    required String host,
    required int port,
    required String certificate,
    required String hubKey,
    required String hubAddress,
    required String edgeKey,
    required String edgeAddress,
    @Default("") String edgeName,
    required int edgePort,
    required int prefix,
    required int coordinatorPort,
    required String edgeKem,
    required HubSigning hubSigning,
    required String poolFirst,
    required String poolLast,
    @Default(IListConst<MachinePin>([])) IList<MachinePin> machines,
    @Default(IListConst<LockPin>([])) IList<LockPin> lockKeys,
    @Default(0) int minRosterVersion,
    @Default(740) int deliverPort,
    @Default("") String rosterDigest,
    @Default("") String previous,
  }) = _Deployment;

  const Deployment._();

  factory Deployment.fromJson(Map<String, Object?> json) =>
      _$DeploymentFromJson(json);

  bool get lockdown => lockKeys.isNotEmpty;

  String get subnet {
    final octets = hubAddress.split(".");
    return "${octets.take(3).join(".")}.0/$prefix";
  }
}
