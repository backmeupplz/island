// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'applied.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Applied {

 String? get config; String? get failure;
/// Create a copy of Applied
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppliedCopyWith<Applied> get copyWith => _$AppliedCopyWithImpl<Applied>(this as Applied, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Applied;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Applied&&(identical(other.config, _this.config) || other.config == _this.config)&&(identical(other.failure, _this.failure) || other.failure == _this.failure));
}


@override
int get hashCode {
  final _this = this as Applied;
  return Object.hash(runtimeType,_this.config,_this.failure);
}

@override
String toString() {
  final _this = this as Applied;
  return 'Applied(config: ${_this.config}, failure: ${_this.failure})';
}


}

/// @nodoc
abstract mixin class $AppliedCopyWith<$Res>  {
  factory $AppliedCopyWith(Applied value, $Res Function(Applied) _then) = _$AppliedCopyWithImpl;
@useResult
$Res call({
 String? config, String? failure
});




}
/// @nodoc
class _$AppliedCopyWithImpl<$Res>
    implements $AppliedCopyWith<$Res> {
  _$AppliedCopyWithImpl(this._self, this._then);

  final Applied _self;
  final $Res Function(Applied) _then;

/// Create a copy of Applied
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? config = freezed,Object? failure = freezed,}) {
  return _then(Applied(
config: freezed == config ? _self.config : config // ignore: cast_nullable_to_non_nullable
as String?,failure: freezed == failure ? _self.failure : failure // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [Applied].
extension AppliedPatterns on Applied {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Applied value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Applied() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Applied value)  $default,){
final _that = this;
switch (_that) {
case _Applied():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Applied value)?  $default,){
final _that = this;
switch (_that) {
case _Applied() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String? config,  String? failure)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Applied() when $default != null:
return $default(_that.config,_that.failure);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String? config,  String? failure)  $default,) {final _that = this;
switch (_that) {
case _Applied():
return $default(_that.config,_that.failure);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String? config,  String? failure)?  $default,) {final _that = this;
switch (_that) {
case _Applied() when $default != null:
return $default(_that.config,_that.failure);case _:
  return null;

}
}

}

/// @nodoc


class _Applied implements Applied {
  const _Applied({this.config, this.failure});
  

@override final  String? config;
@override final  String? failure;

/// Create a copy of Applied
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppliedCopyWith<_Applied> get copyWith => __$AppliedCopyWithImpl<_Applied>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Applied&&(identical(other.config, config) || other.config == config)&&(identical(other.failure, failure) || other.failure == failure));
}


@override
int get hashCode {
    return Object.hash(runtimeType,config,failure);
}

@override
String toString() {
    return 'Applied(config: $config, failure: $failure)';
}


}

/// @nodoc
abstract mixin class _$AppliedCopyWith<$Res> implements $AppliedCopyWith<$Res> {
  factory _$AppliedCopyWith(_Applied value, $Res Function(_Applied) _then) = __$AppliedCopyWithImpl;
@override @useResult
$Res call({
 String? config, String? failure
});




}
/// @nodoc
class __$AppliedCopyWithImpl<$Res>
    implements _$AppliedCopyWith<$Res> {
  __$AppliedCopyWithImpl(this._self, this._then);

  final _Applied _self;
  final $Res Function(_Applied) _then;

/// Create a copy of Applied
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? config = freezed,Object? failure = freezed,}) {
  return _then(_Applied(
config: freezed == config ? _self.config : config // ignore: cast_nullable_to_non_nullable
as String?,failure: freezed == failure ? _self.failure : failure // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
