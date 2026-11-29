// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'deployment.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_LockPin _$LockPinFromJson(Map<String, dynamic> json) => _LockPin(
  name: json['name'] as String,
  ed25519: json['ed25519'] as String,
  mlDsa: json['mlDsa'] as String,
  recovery: json['recovery'] as bool? ?? false,
);

Map<String, dynamic> _$LockPinToJson(_LockPin instance) => <String, dynamic>{
  'name': instance.name,
  'ed25519': instance.ed25519,
  'mlDsa': instance.mlDsa,
  'recovery': instance.recovery,
};

_HubSigning _$HubSigningFromJson(Map<String, dynamic> json) => _HubSigning(
  ed25519: json['ed25519'] as String,
  mlDsa: json['mlDsa'] as String,
);

Map<String, dynamic> _$HubSigningToJson(_HubSigning instance) =>
    <String, dynamic>{'ed25519': instance.ed25519, 'mlDsa': instance.mlDsa};

_MachinePin _$MachinePinFromJson(Map<String, dynamic> json) => _MachinePin(
  address: json['address'] as String,
  publicKey: json['publicKey'] as String,
  name: json['name'] as String? ?? "",
);

Map<String, dynamic> _$MachinePinToJson(_MachinePin instance) =>
    <String, dynamic>{
      'address': instance.address,
      'publicKey': instance.publicKey,
      'name': instance.name,
    };

_Deployment _$DeploymentFromJson(Map<String, dynamic> json) => _Deployment(
  host: json['host'] as String,
  port: (json['port'] as num).toInt(),
  certificate: json['certificate'] as String,
  hubKey: json['hubKey'] as String,
  hubAddress: json['hubAddress'] as String,
  edgeKey: json['edgeKey'] as String,
  edgeAddress: json['edgeAddress'] as String,
  edgeName: json['edgeName'] as String? ?? "",
  edgePort: (json['edgePort'] as num).toInt(),
  prefix: (json['prefix'] as num).toInt(),
  coordinatorPort: (json['coordinatorPort'] as num).toInt(),
  edgeKem: json['edgeKem'] as String,
  hubSigning: HubSigning.fromJson(json['hubSigning'] as Map<String, dynamic>),
  poolFirst: json['poolFirst'] as String,
  poolLast: json['poolLast'] as String,
  machines: json['machines'] == null
      ? const IListConst<MachinePin>([])
      : IList<MachinePin>.fromJson(
          json['machines'],
          (value) => MachinePin.fromJson(value as Map<String, dynamic>),
        ),
  lockKeys: json['lockKeys'] == null
      ? const IListConst<LockPin>([])
      : IList<LockPin>.fromJson(
          json['lockKeys'],
          (value) => LockPin.fromJson(value as Map<String, dynamic>),
        ),
  minRosterVersion: (json['minRosterVersion'] as num?)?.toInt() ?? 0,
  deliverPort: (json['deliverPort'] as num?)?.toInt() ?? 740,
  rosterDigest: json['rosterDigest'] as String? ?? "",
  previous: json['previous'] as String? ?? "",
);

Map<String, dynamic> _$DeploymentToJson(_Deployment instance) =>
    <String, dynamic>{
      'host': instance.host,
      'port': instance.port,
      'certificate': instance.certificate,
      'hubKey': instance.hubKey,
      'hubAddress': instance.hubAddress,
      'edgeKey': instance.edgeKey,
      'edgeAddress': instance.edgeAddress,
      'edgeName': instance.edgeName,
      'edgePort': instance.edgePort,
      'prefix': instance.prefix,
      'coordinatorPort': instance.coordinatorPort,
      'edgeKem': instance.edgeKem,
      'hubSigning': instance.hubSigning,
      'poolFirst': instance.poolFirst,
      'poolLast': instance.poolLast,
      'machines': instance.machines.toJson((value) => value),
      'lockKeys': instance.lockKeys.toJson((value) => value),
      'minRosterVersion': instance.minRosterVersion,
      'deliverPort': instance.deliverPort,
      'rosterDigest': instance.rosterDigest,
      'previous': instance.previous,
    };
