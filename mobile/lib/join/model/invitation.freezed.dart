// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'invitation.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$NetworkPointer {

 String get host; int get port; String get digest;
/// Create a copy of NetworkPointer
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$NetworkPointerCopyWith<NetworkPointer> get copyWith => _$NetworkPointerCopyWithImpl<NetworkPointer>(this as NetworkPointer, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as NetworkPointer;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is NetworkPointer&&(identical(other.host, _this.host) || other.host == _this.host)&&(identical(other.port, _this.port) || other.port == _this.port)&&(identical(other.digest, _this.digest) || other.digest == _this.digest));
}


@override
int get hashCode {
  final _this = this as NetworkPointer;
  return Object.hash(runtimeType,_this.host,_this.port,_this.digest);
}

@override
String toString() {
  final _this = this as NetworkPointer;
  return 'NetworkPointer(host: ${_this.host}, port: ${_this.port}, digest: ${_this.digest})';
}


}

/// @nodoc
abstract mixin class $NetworkPointerCopyWith<$Res>  {
  factory $NetworkPointerCopyWith(NetworkPointer value, $Res Function(NetworkPointer) _then) = _$NetworkPointerCopyWithImpl;
@useResult
$Res call({
 String host, int port, String digest
});




}
/// @nodoc
class _$NetworkPointerCopyWithImpl<$Res>
    implements $NetworkPointerCopyWith<$Res> {
  _$NetworkPointerCopyWithImpl(this._self, this._then);

  final NetworkPointer _self;
  final $Res Function(NetworkPointer) _then;

/// Create a copy of NetworkPointer
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? host = null,Object? port = null,Object? digest = null,}) {
  return _then(NetworkPointer(
host: null == host ? _self.host : host // ignore: cast_nullable_to_non_nullable
as String,port: null == port ? _self.port : port // ignore: cast_nullable_to_non_nullable
as int,digest: null == digest ? _self.digest : digest // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [NetworkPointer].
extension NetworkPointerPatterns on NetworkPointer {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _NetworkPointer value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _NetworkPointer() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _NetworkPointer value)  $default,){
final _that = this;
switch (_that) {
case _NetworkPointer():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _NetworkPointer value)?  $default,){
final _that = this;
switch (_that) {
case _NetworkPointer() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String host,  int port,  String digest)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _NetworkPointer() when $default != null:
return $default(_that.host,_that.port,_that.digest);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String host,  int port,  String digest)  $default,) {final _that = this;
switch (_that) {
case _NetworkPointer():
return $default(_that.host,_that.port,_that.digest);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String host,  int port,  String digest)?  $default,) {final _that = this;
switch (_that) {
case _NetworkPointer() when $default != null:
return $default(_that.host,_that.port,_that.digest);case _:
  return null;

}
}

}

/// @nodoc


class _NetworkPointer extends NetworkPointer {
  const _NetworkPointer({required this.host, required this.port, required this.digest}): super._();
  

@override final  String host;
@override final  int port;
@override final  String digest;

/// Create a copy of NetworkPointer
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$NetworkPointerCopyWith<_NetworkPointer> get copyWith => __$NetworkPointerCopyWithImpl<_NetworkPointer>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _NetworkPointer&&(identical(other.host, host) || other.host == host)&&(identical(other.port, port) || other.port == port)&&(identical(other.digest, digest) || other.digest == digest));
}


@override
int get hashCode {
    return Object.hash(runtimeType,host,port,digest);
}

@override
String toString() {
    return 'NetworkPointer(host: $host, port: $port, digest: $digest)';
}


}

/// @nodoc
abstract mixin class _$NetworkPointerCopyWith<$Res> implements $NetworkPointerCopyWith<$Res> {
  factory _$NetworkPointerCopyWith(_NetworkPointer value, $Res Function(_NetworkPointer) _then) = __$NetworkPointerCopyWithImpl;
@override @useResult
$Res call({
 String host, int port, String digest
});




}
/// @nodoc
class __$NetworkPointerCopyWithImpl<$Res>
    implements _$NetworkPointerCopyWith<$Res> {
  __$NetworkPointerCopyWithImpl(this._self, this._then);

  final _NetworkPointer _self;
  final $Res Function(_NetworkPointer) _then;

/// Create a copy of NetworkPointer
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? host = null,Object? port = null,Object? digest = null,}) {
  return _then(_NetworkPointer(
host: null == host ? _self.host : host // ignore: cast_nullable_to_non_nullable
as String,port: null == port ? _self.port : port // ignore: cast_nullable_to_non_nullable
as int,digest: null == digest ? _self.digest : digest // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$Invitation {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is Invitation);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Invitation()';
}


}

/// @nodoc
class $InvitationCopyWith<$Res>  {
$InvitationCopyWith(Invitation _, $Res Function(Invitation) __);
}


/// Adds pattern-matching-related methods to [Invitation].
extension InvitationPatterns on Invitation {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( InvitationCode value)?  code,TResult Function( InvitationPin value)?  pin,required TResult orElse(),}){
final _that = this;
switch (_that) {
case InvitationCode() when code != null:
return code(_that);case InvitationPin() when pin != null:
return pin(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( InvitationCode value)  code,required TResult Function( InvitationPin value)  pin,}){
final _that = this;
switch (_that) {
case InvitationCode():
return code(_that);case InvitationPin():
return pin(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( InvitationCode value)?  code,TResult? Function( InvitationPin value)?  pin,}){
final _that = this;
switch (_that) {
case InvitationCode() when code != null:
return code(_that);case InvitationPin() when pin != null:
return pin(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String code,  NetworkPointer? network)?  code,TResult Function( String pin)?  pin,required TResult orElse(),}) {final _that = this;
switch (_that) {
case InvitationCode() when code != null:
return code(_that.code,_that.network);case InvitationPin() when pin != null:
return pin(_that.pin);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String code,  NetworkPointer? network)  code,required TResult Function( String pin)  pin,}) {final _that = this;
switch (_that) {
case InvitationCode():
return code(_that.code,_that.network);case InvitationPin():
return pin(_that.pin);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String code,  NetworkPointer? network)?  code,TResult? Function( String pin)?  pin,}) {final _that = this;
switch (_that) {
case InvitationCode() when code != null:
return code(_that.code,_that.network);case InvitationPin() when pin != null:
return pin(_that.pin);case _:
  return null;

}
}

}

/// @nodoc


class InvitationCode extends Invitation {
  const InvitationCode(this.code, {this.network}): super._();
  

 final  String code;
 final  NetworkPointer? network;

/// Create a copy of Invitation
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$InvitationCodeCopyWith<InvitationCode> get copyWith => _$InvitationCodeCopyWithImpl<InvitationCode>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InvitationCode&&(identical(other.code, code) || other.code == code)&&(identical(other.network, network) || other.network == network));
}


@override
int get hashCode {
    return Object.hash(runtimeType,code,network);
}

@override
String toString() {
    return 'Invitation.code(code: $code, network: $network)';
}


}

/// @nodoc
abstract mixin class $InvitationCodeCopyWith<$Res> implements $InvitationCopyWith<$Res> {
  factory $InvitationCodeCopyWith(InvitationCode value, $Res Function(InvitationCode) _then) = _$InvitationCodeCopyWithImpl;
@useResult
$Res call({
 String code, NetworkPointer? network
});


$NetworkPointerCopyWith<$Res>? get network;

}
/// @nodoc
class _$InvitationCodeCopyWithImpl<$Res>
    implements $InvitationCodeCopyWith<$Res> {
  _$InvitationCodeCopyWithImpl(this._self, this._then);

  final InvitationCode _self;
  final $Res Function(InvitationCode) _then;

/// Create a copy of Invitation
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? code = null,Object? network = freezed,}) {
  return _then(InvitationCode(
null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as String,network: freezed == network ? _self.network : network // ignore: cast_nullable_to_non_nullable
as NetworkPointer?,
  ));
}

/// Create a copy of Invitation
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$NetworkPointerCopyWith<$Res>? get network {
    if (_self.network == null) {
    return null;
  }

  return $NetworkPointerCopyWith<$Res>(_self.network!, (value) {
    return _then(_self.copyWith(network: value));
  });
}
}

/// @nodoc


class InvitationPin extends Invitation {
  const InvitationPin(this.pin): super._();
  

 final  String pin;

/// Create a copy of Invitation
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$InvitationPinCopyWith<InvitationPin> get copyWith => _$InvitationPinCopyWithImpl<InvitationPin>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InvitationPin&&(identical(other.pin, pin) || other.pin == pin));
}


@override
int get hashCode {
    return Object.hash(runtimeType,pin);
}

@override
String toString() {
    return 'Invitation.pin(pin: $pin)';
}


}

/// @nodoc
abstract mixin class $InvitationPinCopyWith<$Res> implements $InvitationCopyWith<$Res> {
  factory $InvitationPinCopyWith(InvitationPin value, $Res Function(InvitationPin) _then) = _$InvitationPinCopyWithImpl;
@useResult
$Res call({
 String pin
});




}
/// @nodoc
class _$InvitationPinCopyWithImpl<$Res>
    implements $InvitationPinCopyWith<$Res> {
  _$InvitationPinCopyWithImpl(this._self, this._then);

  final InvitationPin _self;
  final $Res Function(InvitationPin) _then;

/// Create a copy of Invitation
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? pin = null,}) {
  return _then(InvitationPin(
null == pin ? _self.pin : pin // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
