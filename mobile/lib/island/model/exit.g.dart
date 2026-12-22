// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'exit.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_OfferedExit _$OfferedExitFromJson(Map<String, dynamic> json) => _OfferedExit(
  address: json['address'] as String,
  name: json['name'] as String,
  resolver: json['resolver'] as String? ?? "",
  throughHome: json['throughHome'] as bool? ?? false,
);

Map<String, dynamic> _$OfferedExitToJson(_OfferedExit instance) =>
    <String, dynamic>{
      'address': instance.address,
      'name': instance.name,
      'resolver': instance.resolver,
      'throughHome': instance.throughHome,
    };

_ChosenExit _$ChosenExitFromJson(Map<String, dynamic> json) => _ChosenExit(
  offered: OfferedExit.fromJson(json['offered'] as Map<String, dynamic>),
  lan: json['lan'] as bool? ?? false,
  edge: json['edge'] == null
      ? const IListConst<String>([])
      : IList<String>.fromJson(json['edge'], (value) => value as String),
);

Map<String, dynamic> _$ChosenExitToJson(_ChosenExit instance) =>
    <String, dynamic>{
      'offered': instance.offered,
      'lan': instance.lan,
      'edge': instance.edge.toJson((value) => value),
    };
