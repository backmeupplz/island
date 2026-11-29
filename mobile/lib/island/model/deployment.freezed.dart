// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'deployment.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$LockPin {

 String get name; String get ed25519; String get mlDsa; bool get recovery;
/// Create a copy of LockPin
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LockPinCopyWith<LockPin> get copyWith => _$LockPinCopyWithImpl<LockPin>(this as LockPin, _$identity);

  /// Serializes this LockPin to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as LockPin;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LockPin&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.ed25519, _this.ed25519) || other.ed25519 == _this.ed25519)&&(identical(other.mlDsa, _this.mlDsa) || other.mlDsa == _this.mlDsa)&&(identical(other.recovery, _this.recovery) || other.recovery == _this.recovery));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as LockPin;
  return Object.hash(runtimeType,_this.name,_this.ed25519,_this.mlDsa,_this.recovery);
}

@override
String toString() {
  final _this = this as LockPin;
  return 'LockPin(name: ${_this.name}, ed25519: ${_this.ed25519}, mlDsa: ${_this.mlDsa}, recovery: ${_this.recovery})';
}


}

/// @nodoc
abstract mixin class $LockPinCopyWith<$Res>  {
  factory $LockPinCopyWith(LockPin value, $Res Function(LockPin) _then) = _$LockPinCopyWithImpl;
@useResult
$Res call({
 String name, String ed25519, String mlDsa, bool recovery
});




}
/// @nodoc
class _$LockPinCopyWithImpl<$Res>
    implements $LockPinCopyWith<$Res> {
  _$LockPinCopyWithImpl(this._self, this._then);

  final LockPin _self;
  final $Res Function(LockPin) _then;

/// Create a copy of LockPin
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? name = null,Object? ed25519 = null,Object? mlDsa = null,Object? recovery = null,}) {
  return _then(LockPin(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,ed25519: null == ed25519 ? _self.ed25519 : ed25519 // ignore: cast_nullable_to_non_nullable
as String,mlDsa: null == mlDsa ? _self.mlDsa : mlDsa // ignore: cast_nullable_to_non_nullable
as String,recovery: null == recovery ? _self.recovery : recovery // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [LockPin].
extension LockPinPatterns on LockPin {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _LockPin value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _LockPin() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _LockPin value)  $default,){
final _that = this;
switch (_that) {
case _LockPin():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _LockPin value)?  $default,){
final _that = this;
switch (_that) {
case _LockPin() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String name,  String ed25519,  String mlDsa,  bool recovery)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _LockPin() when $default != null:
return $default(_that.name,_that.ed25519,_that.mlDsa,_that.recovery);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String name,  String ed25519,  String mlDsa,  bool recovery)  $default,) {final _that = this;
switch (_that) {
case _LockPin():
return $default(_that.name,_that.ed25519,_that.mlDsa,_that.recovery);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String name,  String ed25519,  String mlDsa,  bool recovery)?  $default,) {final _that = this;
switch (_that) {
case _LockPin() when $default != null:
return $default(_that.name,_that.ed25519,_that.mlDsa,_that.recovery);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _LockPin implements LockPin {
  const _LockPin({required this.name, required this.ed25519, required this.mlDsa, this.recovery = false});
  factory _LockPin.fromJson(Map<String, dynamic> json) => _$LockPinFromJson(json);

@override final  String name;
@override final  String ed25519;
@override final  String mlDsa;
@override@JsonKey() final  bool recovery;

/// Create a copy of LockPin
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$LockPinCopyWith<_LockPin> get copyWith => __$LockPinCopyWithImpl<_LockPin>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$LockPinToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _LockPin&&(identical(other.name, name) || other.name == name)&&(identical(other.ed25519, ed25519) || other.ed25519 == ed25519)&&(identical(other.mlDsa, mlDsa) || other.mlDsa == mlDsa)&&(identical(other.recovery, recovery) || other.recovery == recovery));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,name,ed25519,mlDsa,recovery);
}

@override
String toString() {
    return 'LockPin(name: $name, ed25519: $ed25519, mlDsa: $mlDsa, recovery: $recovery)';
}


}

/// @nodoc
abstract mixin class _$LockPinCopyWith<$Res> implements $LockPinCopyWith<$Res> {
  factory _$LockPinCopyWith(_LockPin value, $Res Function(_LockPin) _then) = __$LockPinCopyWithImpl;
@override @useResult
$Res call({
 String name, String ed25519, String mlDsa, bool recovery
});




}
/// @nodoc
class __$LockPinCopyWithImpl<$Res>
    implements _$LockPinCopyWith<$Res> {
  __$LockPinCopyWithImpl(this._self, this._then);

  final _LockPin _self;
  final $Res Function(_LockPin) _then;

/// Create a copy of LockPin
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? name = null,Object? ed25519 = null,Object? mlDsa = null,Object? recovery = null,}) {
  return _then(_LockPin(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,ed25519: null == ed25519 ? _self.ed25519 : ed25519 // ignore: cast_nullable_to_non_nullable
as String,mlDsa: null == mlDsa ? _self.mlDsa : mlDsa // ignore: cast_nullable_to_non_nullable
as String,recovery: null == recovery ? _self.recovery : recovery // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}


/// @nodoc
mixin _$HubSigning {

 String get ed25519; String get mlDsa;
/// Create a copy of HubSigning
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HubSigningCopyWith<HubSigning> get copyWith => _$HubSigningCopyWithImpl<HubSigning>(this as HubSigning, _$identity);

  /// Serializes this HubSigning to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as HubSigning;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is HubSigning&&(identical(other.ed25519, _this.ed25519) || other.ed25519 == _this.ed25519)&&(identical(other.mlDsa, _this.mlDsa) || other.mlDsa == _this.mlDsa));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as HubSigning;
  return Object.hash(runtimeType,_this.ed25519,_this.mlDsa);
}

@override
String toString() {
  final _this = this as HubSigning;
  return 'HubSigning(ed25519: ${_this.ed25519}, mlDsa: ${_this.mlDsa})';
}


}

/// @nodoc
abstract mixin class $HubSigningCopyWith<$Res>  {
  factory $HubSigningCopyWith(HubSigning value, $Res Function(HubSigning) _then) = _$HubSigningCopyWithImpl;
@useResult
$Res call({
 String ed25519, String mlDsa
});




}
/// @nodoc
class _$HubSigningCopyWithImpl<$Res>
    implements $HubSigningCopyWith<$Res> {
  _$HubSigningCopyWithImpl(this._self, this._then);

  final HubSigning _self;
  final $Res Function(HubSigning) _then;

/// Create a copy of HubSigning
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? ed25519 = null,Object? mlDsa = null,}) {
  return _then(HubSigning(
ed25519: null == ed25519 ? _self.ed25519 : ed25519 // ignore: cast_nullable_to_non_nullable
as String,mlDsa: null == mlDsa ? _self.mlDsa : mlDsa // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [HubSigning].
extension HubSigningPatterns on HubSigning {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _HubSigning value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _HubSigning() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _HubSigning value)  $default,){
final _that = this;
switch (_that) {
case _HubSigning():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _HubSigning value)?  $default,){
final _that = this;
switch (_that) {
case _HubSigning() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String ed25519,  String mlDsa)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _HubSigning() when $default != null:
return $default(_that.ed25519,_that.mlDsa);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String ed25519,  String mlDsa)  $default,) {final _that = this;
switch (_that) {
case _HubSigning():
return $default(_that.ed25519,_that.mlDsa);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String ed25519,  String mlDsa)?  $default,) {final _that = this;
switch (_that) {
case _HubSigning() when $default != null:
return $default(_that.ed25519,_that.mlDsa);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _HubSigning implements HubSigning {
  const _HubSigning({required this.ed25519, required this.mlDsa});
  factory _HubSigning.fromJson(Map<String, dynamic> json) => _$HubSigningFromJson(json);

@override final  String ed25519;
@override final  String mlDsa;

/// Create a copy of HubSigning
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$HubSigningCopyWith<_HubSigning> get copyWith => __$HubSigningCopyWithImpl<_HubSigning>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$HubSigningToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _HubSigning&&(identical(other.ed25519, ed25519) || other.ed25519 == ed25519)&&(identical(other.mlDsa, mlDsa) || other.mlDsa == mlDsa));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,ed25519,mlDsa);
}

@override
String toString() {
    return 'HubSigning(ed25519: $ed25519, mlDsa: $mlDsa)';
}


}

/// @nodoc
abstract mixin class _$HubSigningCopyWith<$Res> implements $HubSigningCopyWith<$Res> {
  factory _$HubSigningCopyWith(_HubSigning value, $Res Function(_HubSigning) _then) = __$HubSigningCopyWithImpl;
@override @useResult
$Res call({
 String ed25519, String mlDsa
});




}
/// @nodoc
class __$HubSigningCopyWithImpl<$Res>
    implements _$HubSigningCopyWith<$Res> {
  __$HubSigningCopyWithImpl(this._self, this._then);

  final _HubSigning _self;
  final $Res Function(_HubSigning) _then;

/// Create a copy of HubSigning
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? ed25519 = null,Object? mlDsa = null,}) {
  return _then(_HubSigning(
ed25519: null == ed25519 ? _self.ed25519 : ed25519 // ignore: cast_nullable_to_non_nullable
as String,mlDsa: null == mlDsa ? _self.mlDsa : mlDsa // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}


/// @nodoc
mixin _$MachinePin {

 String get address; String get publicKey; String get name;
/// Create a copy of MachinePin
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$MachinePinCopyWith<MachinePin> get copyWith => _$MachinePinCopyWithImpl<MachinePin>(this as MachinePin, _$identity);

  /// Serializes this MachinePin to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as MachinePin;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MachinePin&&(identical(other.address, _this.address) || other.address == _this.address)&&(identical(other.publicKey, _this.publicKey) || other.publicKey == _this.publicKey)&&(identical(other.name, _this.name) || other.name == _this.name));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as MachinePin;
  return Object.hash(runtimeType,_this.address,_this.publicKey,_this.name);
}

@override
String toString() {
  final _this = this as MachinePin;
  return 'MachinePin(address: ${_this.address}, publicKey: ${_this.publicKey}, name: ${_this.name})';
}


}

/// @nodoc
abstract mixin class $MachinePinCopyWith<$Res>  {
  factory $MachinePinCopyWith(MachinePin value, $Res Function(MachinePin) _then) = _$MachinePinCopyWithImpl;
@useResult
$Res call({
 String address, String publicKey, String name
});




}
/// @nodoc
class _$MachinePinCopyWithImpl<$Res>
    implements $MachinePinCopyWith<$Res> {
  _$MachinePinCopyWithImpl(this._self, this._then);

  final MachinePin _self;
  final $Res Function(MachinePin) _then;

/// Create a copy of MachinePin
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? address = null,Object? publicKey = null,Object? name = null,}) {
  return _then(MachinePin(
address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,publicKey: null == publicKey ? _self.publicKey : publicKey // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [MachinePin].
extension MachinePinPatterns on MachinePin {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _MachinePin value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _MachinePin() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _MachinePin value)  $default,){
final _that = this;
switch (_that) {
case _MachinePin():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _MachinePin value)?  $default,){
final _that = this;
switch (_that) {
case _MachinePin() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String address,  String publicKey,  String name)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _MachinePin() when $default != null:
return $default(_that.address,_that.publicKey,_that.name);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String address,  String publicKey,  String name)  $default,) {final _that = this;
switch (_that) {
case _MachinePin():
return $default(_that.address,_that.publicKey,_that.name);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String address,  String publicKey,  String name)?  $default,) {final _that = this;
switch (_that) {
case _MachinePin() when $default != null:
return $default(_that.address,_that.publicKey,_that.name);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _MachinePin implements MachinePin {
  const _MachinePin({required this.address, required this.publicKey, this.name = ""});
  factory _MachinePin.fromJson(Map<String, dynamic> json) => _$MachinePinFromJson(json);

@override final  String address;
@override final  String publicKey;
@override@JsonKey() final  String name;

/// Create a copy of MachinePin
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$MachinePinCopyWith<_MachinePin> get copyWith => __$MachinePinCopyWithImpl<_MachinePin>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$MachinePinToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _MachinePin&&(identical(other.address, address) || other.address == address)&&(identical(other.publicKey, publicKey) || other.publicKey == publicKey)&&(identical(other.name, name) || other.name == name));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,address,publicKey,name);
}

@override
String toString() {
    return 'MachinePin(address: $address, publicKey: $publicKey, name: $name)';
}


}

/// @nodoc
abstract mixin class _$MachinePinCopyWith<$Res> implements $MachinePinCopyWith<$Res> {
  factory _$MachinePinCopyWith(_MachinePin value, $Res Function(_MachinePin) _then) = __$MachinePinCopyWithImpl;
@override @useResult
$Res call({
 String address, String publicKey, String name
});




}
/// @nodoc
class __$MachinePinCopyWithImpl<$Res>
    implements _$MachinePinCopyWith<$Res> {
  __$MachinePinCopyWithImpl(this._self, this._then);

  final _MachinePin _self;
  final $Res Function(_MachinePin) _then;

/// Create a copy of MachinePin
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? address = null,Object? publicKey = null,Object? name = null,}) {
  return _then(_MachinePin(
address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,publicKey: null == publicKey ? _self.publicKey : publicKey // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}


/// @nodoc
mixin _$Deployment {

 String get host; int get port; String get certificate; String get hubKey; String get hubAddress; String get edgeKey; String get edgeAddress; String get edgeName; int get edgePort; int get prefix; int get coordinatorPort; String get edgeKem; HubSigning get hubSigning; String get poolFirst; String get poolLast; IList<MachinePin> get machines; IList<LockPin> get lockKeys; int get minRosterVersion; int get deliverPort; String get rosterDigest; String get previous;
/// Create a copy of Deployment
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DeploymentCopyWith<Deployment> get copyWith => _$DeploymentCopyWithImpl<Deployment>(this as Deployment, _$identity);

  /// Serializes this Deployment to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as Deployment;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Deployment&&(identical(other.host, _this.host) || other.host == _this.host)&&(identical(other.port, _this.port) || other.port == _this.port)&&(identical(other.certificate, _this.certificate) || other.certificate == _this.certificate)&&(identical(other.hubKey, _this.hubKey) || other.hubKey == _this.hubKey)&&(identical(other.hubAddress, _this.hubAddress) || other.hubAddress == _this.hubAddress)&&(identical(other.edgeKey, _this.edgeKey) || other.edgeKey == _this.edgeKey)&&(identical(other.edgeAddress, _this.edgeAddress) || other.edgeAddress == _this.edgeAddress)&&(identical(other.edgeName, _this.edgeName) || other.edgeName == _this.edgeName)&&(identical(other.edgePort, _this.edgePort) || other.edgePort == _this.edgePort)&&(identical(other.prefix, _this.prefix) || other.prefix == _this.prefix)&&(identical(other.coordinatorPort, _this.coordinatorPort) || other.coordinatorPort == _this.coordinatorPort)&&(identical(other.edgeKem, _this.edgeKem) || other.edgeKem == _this.edgeKem)&&(identical(other.hubSigning, _this.hubSigning) || other.hubSigning == _this.hubSigning)&&(identical(other.poolFirst, _this.poolFirst) || other.poolFirst == _this.poolFirst)&&(identical(other.poolLast, _this.poolLast) || other.poolLast == _this.poolLast)&&const DeepCollectionEquality().equals(other.machines, _this.machines)&&const DeepCollectionEquality().equals(other.lockKeys, _this.lockKeys)&&(identical(other.minRosterVersion, _this.minRosterVersion) || other.minRosterVersion == _this.minRosterVersion)&&(identical(other.deliverPort, _this.deliverPort) || other.deliverPort == _this.deliverPort)&&(identical(other.rosterDigest, _this.rosterDigest) || other.rosterDigest == _this.rosterDigest)&&(identical(other.previous, _this.previous) || other.previous == _this.previous));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Deployment;
  return Object.hashAll([runtimeType,_this.host,_this.port,_this.certificate,_this.hubKey,_this.hubAddress,_this.edgeKey,_this.edgeAddress,_this.edgeName,_this.edgePort,_this.prefix,_this.coordinatorPort,_this.edgeKem,_this.hubSigning,_this.poolFirst,_this.poolLast,const DeepCollectionEquality().hash(_this.machines),const DeepCollectionEquality().hash(_this.lockKeys),_this.minRosterVersion,_this.deliverPort,_this.rosterDigest,_this.previous]);
}

@override
String toString() {
  final _this = this as Deployment;
  return 'Deployment(host: ${_this.host}, port: ${_this.port}, certificate: ${_this.certificate}, hubKey: ${_this.hubKey}, hubAddress: ${_this.hubAddress}, edgeKey: ${_this.edgeKey}, edgeAddress: ${_this.edgeAddress}, edgeName: ${_this.edgeName}, edgePort: ${_this.edgePort}, prefix: ${_this.prefix}, coordinatorPort: ${_this.coordinatorPort}, edgeKem: ${_this.edgeKem}, hubSigning: ${_this.hubSigning}, poolFirst: ${_this.poolFirst}, poolLast: ${_this.poolLast}, machines: ${_this.machines}, lockKeys: ${_this.lockKeys}, minRosterVersion: ${_this.minRosterVersion}, deliverPort: ${_this.deliverPort}, rosterDigest: ${_this.rosterDigest}, previous: ${_this.previous})';
}


}

/// @nodoc
abstract mixin class $DeploymentCopyWith<$Res>  {
  factory $DeploymentCopyWith(Deployment value, $Res Function(Deployment) _then) = _$DeploymentCopyWithImpl;
@useResult
$Res call({
 String host, int port, String certificate, String hubKey, String hubAddress, String edgeKey, String edgeAddress, String edgeName, int edgePort, int prefix, int coordinatorPort, String edgeKem, HubSigning hubSigning, String poolFirst, String poolLast, IList<MachinePin> machines, IList<LockPin> lockKeys, int minRosterVersion, int deliverPort, String rosterDigest, String previous
});


$HubSigningCopyWith<$Res> get hubSigning;

}
/// @nodoc
class _$DeploymentCopyWithImpl<$Res>
    implements $DeploymentCopyWith<$Res> {
  _$DeploymentCopyWithImpl(this._self, this._then);

  final Deployment _self;
  final $Res Function(Deployment) _then;

/// Create a copy of Deployment
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? host = null,Object? port = null,Object? certificate = null,Object? hubKey = null,Object? hubAddress = null,Object? edgeKey = null,Object? edgeAddress = null,Object? edgeName = null,Object? edgePort = null,Object? prefix = null,Object? coordinatorPort = null,Object? edgeKem = null,Object? hubSigning = null,Object? poolFirst = null,Object? poolLast = null,Object? machines = null,Object? lockKeys = null,Object? minRosterVersion = null,Object? deliverPort = null,Object? rosterDigest = null,Object? previous = null,}) {
  return _then(Deployment(
host: null == host ? _self.host : host // ignore: cast_nullable_to_non_nullable
as String,port: null == port ? _self.port : port // ignore: cast_nullable_to_non_nullable
as int,certificate: null == certificate ? _self.certificate : certificate // ignore: cast_nullable_to_non_nullable
as String,hubKey: null == hubKey ? _self.hubKey : hubKey // ignore: cast_nullable_to_non_nullable
as String,hubAddress: null == hubAddress ? _self.hubAddress : hubAddress // ignore: cast_nullable_to_non_nullable
as String,edgeKey: null == edgeKey ? _self.edgeKey : edgeKey // ignore: cast_nullable_to_non_nullable
as String,edgeAddress: null == edgeAddress ? _self.edgeAddress : edgeAddress // ignore: cast_nullable_to_non_nullable
as String,edgeName: null == edgeName ? _self.edgeName : edgeName // ignore: cast_nullable_to_non_nullable
as String,edgePort: null == edgePort ? _self.edgePort : edgePort // ignore: cast_nullable_to_non_nullable
as int,prefix: null == prefix ? _self.prefix : prefix // ignore: cast_nullable_to_non_nullable
as int,coordinatorPort: null == coordinatorPort ? _self.coordinatorPort : coordinatorPort // ignore: cast_nullable_to_non_nullable
as int,edgeKem: null == edgeKem ? _self.edgeKem : edgeKem // ignore: cast_nullable_to_non_nullable
as String,hubSigning: null == hubSigning ? _self.hubSigning : hubSigning // ignore: cast_nullable_to_non_nullable
as HubSigning,poolFirst: null == poolFirst ? _self.poolFirst : poolFirst // ignore: cast_nullable_to_non_nullable
as String,poolLast: null == poolLast ? _self.poolLast : poolLast // ignore: cast_nullable_to_non_nullable
as String,machines: null == machines ? _self.machines : machines // ignore: cast_nullable_to_non_nullable
as IList<MachinePin>,lockKeys: null == lockKeys ? _self.lockKeys : lockKeys // ignore: cast_nullable_to_non_nullable
as IList<LockPin>,minRosterVersion: null == minRosterVersion ? _self.minRosterVersion : minRosterVersion // ignore: cast_nullable_to_non_nullable
as int,deliverPort: null == deliverPort ? _self.deliverPort : deliverPort // ignore: cast_nullable_to_non_nullable
as int,rosterDigest: null == rosterDigest ? _self.rosterDigest : rosterDigest // ignore: cast_nullable_to_non_nullable
as String,previous: null == previous ? _self.previous : previous // ignore: cast_nullable_to_non_nullable
as String,
  ));
}
/// Create a copy of Deployment
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$HubSigningCopyWith<$Res> get hubSigning {
  
  return $HubSigningCopyWith<$Res>(_self.hubSigning, (value) {
    return _then(_self.copyWith(hubSigning: value));
  });
}
}


/// Adds pattern-matching-related methods to [Deployment].
extension DeploymentPatterns on Deployment {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Deployment value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Deployment() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Deployment value)  $default,){
final _that = this;
switch (_that) {
case _Deployment():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Deployment value)?  $default,){
final _that = this;
switch (_that) {
case _Deployment() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String host,  int port,  String certificate,  String hubKey,  String hubAddress,  String edgeKey,  String edgeAddress,  String edgeName,  int edgePort,  int prefix,  int coordinatorPort,  String edgeKem,  HubSigning hubSigning,  String poolFirst,  String poolLast,  IList<MachinePin> machines,  IList<LockPin> lockKeys,  int minRosterVersion,  int deliverPort,  String rosterDigest,  String previous)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Deployment() when $default != null:
return $default(_that.host,_that.port,_that.certificate,_that.hubKey,_that.hubAddress,_that.edgeKey,_that.edgeAddress,_that.edgeName,_that.edgePort,_that.prefix,_that.coordinatorPort,_that.edgeKem,_that.hubSigning,_that.poolFirst,_that.poolLast,_that.machines,_that.lockKeys,_that.minRosterVersion,_that.deliverPort,_that.rosterDigest,_that.previous);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String host,  int port,  String certificate,  String hubKey,  String hubAddress,  String edgeKey,  String edgeAddress,  String edgeName,  int edgePort,  int prefix,  int coordinatorPort,  String edgeKem,  HubSigning hubSigning,  String poolFirst,  String poolLast,  IList<MachinePin> machines,  IList<LockPin> lockKeys,  int minRosterVersion,  int deliverPort,  String rosterDigest,  String previous)  $default,) {final _that = this;
switch (_that) {
case _Deployment():
return $default(_that.host,_that.port,_that.certificate,_that.hubKey,_that.hubAddress,_that.edgeKey,_that.edgeAddress,_that.edgeName,_that.edgePort,_that.prefix,_that.coordinatorPort,_that.edgeKem,_that.hubSigning,_that.poolFirst,_that.poolLast,_that.machines,_that.lockKeys,_that.minRosterVersion,_that.deliverPort,_that.rosterDigest,_that.previous);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String host,  int port,  String certificate,  String hubKey,  String hubAddress,  String edgeKey,  String edgeAddress,  String edgeName,  int edgePort,  int prefix,  int coordinatorPort,  String edgeKem,  HubSigning hubSigning,  String poolFirst,  String poolLast,  IList<MachinePin> machines,  IList<LockPin> lockKeys,  int minRosterVersion,  int deliverPort,  String rosterDigest,  String previous)?  $default,) {final _that = this;
switch (_that) {
case _Deployment() when $default != null:
return $default(_that.host,_that.port,_that.certificate,_that.hubKey,_that.hubAddress,_that.edgeKey,_that.edgeAddress,_that.edgeName,_that.edgePort,_that.prefix,_that.coordinatorPort,_that.edgeKem,_that.hubSigning,_that.poolFirst,_that.poolLast,_that.machines,_that.lockKeys,_that.minRosterVersion,_that.deliverPort,_that.rosterDigest,_that.previous);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _Deployment extends Deployment {
  const _Deployment({required this.host, required this.port, required this.certificate, required this.hubKey, required this.hubAddress, required this.edgeKey, required this.edgeAddress, this.edgeName = "", required this.edgePort, required this.prefix, required this.coordinatorPort, required this.edgeKem, required this.hubSigning, required this.poolFirst, required this.poolLast, this.machines = const IListConst<MachinePin>([]), this.lockKeys = const IListConst<LockPin>([]), this.minRosterVersion = 0, this.deliverPort = 740, this.rosterDigest = "", this.previous = ""}): super._();
  factory _Deployment.fromJson(Map<String, dynamic> json) => _$DeploymentFromJson(json);

@override final  String host;
@override final  int port;
@override final  String certificate;
@override final  String hubKey;
@override final  String hubAddress;
@override final  String edgeKey;
@override final  String edgeAddress;
@override@JsonKey() final  String edgeName;
@override final  int edgePort;
@override final  int prefix;
@override final  int coordinatorPort;
@override final  String edgeKem;
@override final  HubSigning hubSigning;
@override final  String poolFirst;
@override final  String poolLast;
@override@JsonKey() final  IList<MachinePin> machines;
@override@JsonKey() final  IList<LockPin> lockKeys;
@override@JsonKey() final  int minRosterVersion;
@override@JsonKey() final  int deliverPort;
@override@JsonKey() final  String rosterDigest;
@override@JsonKey() final  String previous;

/// Create a copy of Deployment
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DeploymentCopyWith<_Deployment> get copyWith => __$DeploymentCopyWithImpl<_Deployment>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DeploymentToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Deployment&&(identical(other.host, host) || other.host == host)&&(identical(other.port, port) || other.port == port)&&(identical(other.certificate, certificate) || other.certificate == certificate)&&(identical(other.hubKey, hubKey) || other.hubKey == hubKey)&&(identical(other.hubAddress, hubAddress) || other.hubAddress == hubAddress)&&(identical(other.edgeKey, edgeKey) || other.edgeKey == edgeKey)&&(identical(other.edgeAddress, edgeAddress) || other.edgeAddress == edgeAddress)&&(identical(other.edgeName, edgeName) || other.edgeName == edgeName)&&(identical(other.edgePort, edgePort) || other.edgePort == edgePort)&&(identical(other.prefix, prefix) || other.prefix == prefix)&&(identical(other.coordinatorPort, coordinatorPort) || other.coordinatorPort == coordinatorPort)&&(identical(other.edgeKem, edgeKem) || other.edgeKem == edgeKem)&&(identical(other.hubSigning, hubSigning) || other.hubSigning == hubSigning)&&(identical(other.poolFirst, poolFirst) || other.poolFirst == poolFirst)&&(identical(other.poolLast, poolLast) || other.poolLast == poolLast)&&const DeepCollectionEquality().equals(other.machines, machines)&&const DeepCollectionEquality().equals(other.lockKeys, lockKeys)&&(identical(other.minRosterVersion, minRosterVersion) || other.minRosterVersion == minRosterVersion)&&(identical(other.deliverPort, deliverPort) || other.deliverPort == deliverPort)&&(identical(other.rosterDigest, rosterDigest) || other.rosterDigest == rosterDigest)&&(identical(other.previous, previous) || other.previous == previous));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hashAll([runtimeType,host,port,certificate,hubKey,hubAddress,edgeKey,edgeAddress,edgeName,edgePort,prefix,coordinatorPort,edgeKem,hubSigning,poolFirst,poolLast,const DeepCollectionEquality().hash(machines),const DeepCollectionEquality().hash(lockKeys),minRosterVersion,deliverPort,rosterDigest,previous]);
}

@override
String toString() {
    return 'Deployment(host: $host, port: $port, certificate: $certificate, hubKey: $hubKey, hubAddress: $hubAddress, edgeKey: $edgeKey, edgeAddress: $edgeAddress, edgeName: $edgeName, edgePort: $edgePort, prefix: $prefix, coordinatorPort: $coordinatorPort, edgeKem: $edgeKem, hubSigning: $hubSigning, poolFirst: $poolFirst, poolLast: $poolLast, machines: $machines, lockKeys: $lockKeys, minRosterVersion: $minRosterVersion, deliverPort: $deliverPort, rosterDigest: $rosterDigest, previous: $previous)';
}


}

/// @nodoc
abstract mixin class _$DeploymentCopyWith<$Res> implements $DeploymentCopyWith<$Res> {
  factory _$DeploymentCopyWith(_Deployment value, $Res Function(_Deployment) _then) = __$DeploymentCopyWithImpl;
@override @useResult
$Res call({
 String host, int port, String certificate, String hubKey, String hubAddress, String edgeKey, String edgeAddress, String edgeName, int edgePort, int prefix, int coordinatorPort, String edgeKem, HubSigning hubSigning, String poolFirst, String poolLast, IList<MachinePin> machines, IList<LockPin> lockKeys, int minRosterVersion, int deliverPort, String rosterDigest, String previous
});


@override $HubSigningCopyWith<$Res> get hubSigning;

}
/// @nodoc
class __$DeploymentCopyWithImpl<$Res>
    implements _$DeploymentCopyWith<$Res> {
  __$DeploymentCopyWithImpl(this._self, this._then);

  final _Deployment _self;
  final $Res Function(_Deployment) _then;

/// Create a copy of Deployment
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? host = null,Object? port = null,Object? certificate = null,Object? hubKey = null,Object? hubAddress = null,Object? edgeKey = null,Object? edgeAddress = null,Object? edgeName = null,Object? edgePort = null,Object? prefix = null,Object? coordinatorPort = null,Object? edgeKem = null,Object? hubSigning = null,Object? poolFirst = null,Object? poolLast = null,Object? machines = null,Object? lockKeys = null,Object? minRosterVersion = null,Object? deliverPort = null,Object? rosterDigest = null,Object? previous = null,}) {
  return _then(_Deployment(
host: null == host ? _self.host : host // ignore: cast_nullable_to_non_nullable
as String,port: null == port ? _self.port : port // ignore: cast_nullable_to_non_nullable
as int,certificate: null == certificate ? _self.certificate : certificate // ignore: cast_nullable_to_non_nullable
as String,hubKey: null == hubKey ? _self.hubKey : hubKey // ignore: cast_nullable_to_non_nullable
as String,hubAddress: null == hubAddress ? _self.hubAddress : hubAddress // ignore: cast_nullable_to_non_nullable
as String,edgeKey: null == edgeKey ? _self.edgeKey : edgeKey // ignore: cast_nullable_to_non_nullable
as String,edgeAddress: null == edgeAddress ? _self.edgeAddress : edgeAddress // ignore: cast_nullable_to_non_nullable
as String,edgeName: null == edgeName ? _self.edgeName : edgeName // ignore: cast_nullable_to_non_nullable
as String,edgePort: null == edgePort ? _self.edgePort : edgePort // ignore: cast_nullable_to_non_nullable
as int,prefix: null == prefix ? _self.prefix : prefix // ignore: cast_nullable_to_non_nullable
as int,coordinatorPort: null == coordinatorPort ? _self.coordinatorPort : coordinatorPort // ignore: cast_nullable_to_non_nullable
as int,edgeKem: null == edgeKem ? _self.edgeKem : edgeKem // ignore: cast_nullable_to_non_nullable
as String,hubSigning: null == hubSigning ? _self.hubSigning : hubSigning // ignore: cast_nullable_to_non_nullable
as HubSigning,poolFirst: null == poolFirst ? _self.poolFirst : poolFirst // ignore: cast_nullable_to_non_nullable
as String,poolLast: null == poolLast ? _self.poolLast : poolLast // ignore: cast_nullable_to_non_nullable
as String,machines: null == machines ? _self.machines : machines // ignore: cast_nullable_to_non_nullable
as IList<MachinePin>,lockKeys: null == lockKeys ? _self.lockKeys : lockKeys // ignore: cast_nullable_to_non_nullable
as IList<LockPin>,minRosterVersion: null == minRosterVersion ? _self.minRosterVersion : minRosterVersion // ignore: cast_nullable_to_non_nullable
as int,deliverPort: null == deliverPort ? _self.deliverPort : deliverPort // ignore: cast_nullable_to_non_nullable
as int,rosterDigest: null == rosterDigest ? _self.rosterDigest : rosterDigest // ignore: cast_nullable_to_non_nullable
as String,previous: null == previous ? _self.previous : previous // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

/// Create a copy of Deployment
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$HubSigningCopyWith<$Res> get hubSigning {
  
  return $HubSigningCopyWith<$Res>(_self.hubSigning, (value) {
    return _then(_self.copyWith(hubSigning: value));
  });
}
}

// dart format on
