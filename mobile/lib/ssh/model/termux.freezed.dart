// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'termux.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TermuxOutcome {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TermuxOutcome);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'TermuxOutcome()';
}


}

/// @nodoc
class $TermuxOutcomeCopyWith<$Res>  {
$TermuxOutcomeCopyWith(TermuxOutcome _, $Res Function(TermuxOutcome) __);
}


/// Adds pattern-matching-related methods to [TermuxOutcome].
extension TermuxOutcomePatterns on TermuxOutcome {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( TermuxRan value)?  ran,TResult Function( TermuxAbsent value)?  missing,TResult Function( TermuxFailed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case TermuxRan() when ran != null:
return ran(_that);case TermuxAbsent() when missing != null:
return missing(_that);case TermuxFailed() when failed != null:
return failed(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( TermuxRan value)  ran,required TResult Function( TermuxAbsent value)  missing,required TResult Function( TermuxFailed value)  failed,}){
final _that = this;
switch (_that) {
case TermuxRan():
return ran(_that);case TermuxAbsent():
return missing(_that);case TermuxFailed():
return failed(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( TermuxRan value)?  ran,TResult? Function( TermuxAbsent value)?  missing,TResult? Function( TermuxFailed value)?  failed,}){
final _that = this;
switch (_that) {
case TermuxRan() when ran != null:
return ran(_that);case TermuxAbsent() when missing != null:
return missing(_that);case TermuxFailed() when failed != null:
return failed(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String stdout)?  ran,TResult Function( TermuxMissing what)?  missing,TResult Function( String reason)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case TermuxRan() when ran != null:
return ran(_that.stdout);case TermuxAbsent() when missing != null:
return missing(_that.what);case TermuxFailed() when failed != null:
return failed(_that.reason);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String stdout)  ran,required TResult Function( TermuxMissing what)  missing,required TResult Function( String reason)  failed,}) {final _that = this;
switch (_that) {
case TermuxRan():
return ran(_that.stdout);case TermuxAbsent():
return missing(_that.what);case TermuxFailed():
return failed(_that.reason);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String stdout)?  ran,TResult? Function( TermuxMissing what)?  missing,TResult? Function( String reason)?  failed,}) {final _that = this;
switch (_that) {
case TermuxRan() when ran != null:
return ran(_that.stdout);case TermuxAbsent() when missing != null:
return missing(_that.what);case TermuxFailed() when failed != null:
return failed(_that.reason);case _:
  return null;

}
}

}

/// @nodoc


class TermuxRan implements TermuxOutcome {
  const TermuxRan(this.stdout);
  

 final  String stdout;

/// Create a copy of TermuxOutcome
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TermuxRanCopyWith<TermuxRan> get copyWith => _$TermuxRanCopyWithImpl<TermuxRan>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TermuxRan&&(identical(other.stdout, stdout) || other.stdout == stdout));
}


@override
int get hashCode {
    return Object.hash(runtimeType,stdout);
}

@override
String toString() {
    return 'TermuxOutcome.ran(stdout: $stdout)';
}


}

/// @nodoc
abstract mixin class $TermuxRanCopyWith<$Res> implements $TermuxOutcomeCopyWith<$Res> {
  factory $TermuxRanCopyWith(TermuxRan value, $Res Function(TermuxRan) _then) = _$TermuxRanCopyWithImpl;
@useResult
$Res call({
 String stdout
});




}
/// @nodoc
class _$TermuxRanCopyWithImpl<$Res>
    implements $TermuxRanCopyWith<$Res> {
  _$TermuxRanCopyWithImpl(this._self, this._then);

  final TermuxRan _self;
  final $Res Function(TermuxRan) _then;

/// Create a copy of TermuxOutcome
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? stdout = null,}) {
  return _then(TermuxRan(
null == stdout ? _self.stdout : stdout // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class TermuxAbsent implements TermuxOutcome {
  const TermuxAbsent(this.what);
  

 final  TermuxMissing what;

/// Create a copy of TermuxOutcome
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TermuxAbsentCopyWith<TermuxAbsent> get copyWith => _$TermuxAbsentCopyWithImpl<TermuxAbsent>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TermuxAbsent&&(identical(other.what, what) || other.what == what));
}


@override
int get hashCode {
    return Object.hash(runtimeType,what);
}

@override
String toString() {
    return 'TermuxOutcome.missing(what: $what)';
}


}

/// @nodoc
abstract mixin class $TermuxAbsentCopyWith<$Res> implements $TermuxOutcomeCopyWith<$Res> {
  factory $TermuxAbsentCopyWith(TermuxAbsent value, $Res Function(TermuxAbsent) _then) = _$TermuxAbsentCopyWithImpl;
@useResult
$Res call({
 TermuxMissing what
});




}
/// @nodoc
class _$TermuxAbsentCopyWithImpl<$Res>
    implements $TermuxAbsentCopyWith<$Res> {
  _$TermuxAbsentCopyWithImpl(this._self, this._then);

  final TermuxAbsent _self;
  final $Res Function(TermuxAbsent) _then;

/// Create a copy of TermuxOutcome
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? what = null,}) {
  return _then(TermuxAbsent(
null == what ? _self.what : what // ignore: cast_nullable_to_non_nullable
as TermuxMissing,
  ));
}


}

/// @nodoc


class TermuxFailed implements TermuxOutcome {
  const TermuxFailed(this.reason);
  

 final  String reason;

/// Create a copy of TermuxOutcome
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TermuxFailedCopyWith<TermuxFailed> get copyWith => _$TermuxFailedCopyWithImpl<TermuxFailed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TermuxFailed&&(identical(other.reason, reason) || other.reason == reason));
}


@override
int get hashCode {
    return Object.hash(runtimeType,reason);
}

@override
String toString() {
    return 'TermuxOutcome.failed(reason: $reason)';
}


}

/// @nodoc
abstract mixin class $TermuxFailedCopyWith<$Res> implements $TermuxOutcomeCopyWith<$Res> {
  factory $TermuxFailedCopyWith(TermuxFailed value, $Res Function(TermuxFailed) _then) = _$TermuxFailedCopyWithImpl;
@useResult
$Res call({
 String reason
});




}
/// @nodoc
class _$TermuxFailedCopyWithImpl<$Res>
    implements $TermuxFailedCopyWith<$Res> {
  _$TermuxFailedCopyWithImpl(this._self, this._then);

  final TermuxFailed _self;
  final $Res Function(TermuxFailed) _then;

/// Create a copy of TermuxOutcome
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? reason = null,}) {
  return _then(TermuxFailed(
null == reason ? _self.reason : reason // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$TermuxKey {

 String get publicKey; int? get renewAfter; bool get revoked;
/// Create a copy of TermuxKey
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TermuxKeyCopyWith<TermuxKey> get copyWith => _$TermuxKeyCopyWithImpl<TermuxKey>(this as TermuxKey, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as TermuxKey;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TermuxKey&&(identical(other.publicKey, _this.publicKey) || other.publicKey == _this.publicKey)&&(identical(other.renewAfter, _this.renewAfter) || other.renewAfter == _this.renewAfter)&&(identical(other.revoked, _this.revoked) || other.revoked == _this.revoked));
}


@override
int get hashCode {
  final _this = this as TermuxKey;
  return Object.hash(runtimeType,_this.publicKey,_this.renewAfter,_this.revoked);
}

@override
String toString() {
  final _this = this as TermuxKey;
  return 'TermuxKey(publicKey: ${_this.publicKey}, renewAfter: ${_this.renewAfter}, revoked: ${_this.revoked})';
}


}

/// @nodoc
abstract mixin class $TermuxKeyCopyWith<$Res>  {
  factory $TermuxKeyCopyWith(TermuxKey value, $Res Function(TermuxKey) _then) = _$TermuxKeyCopyWithImpl;
@useResult
$Res call({
 String publicKey, int? renewAfter, bool revoked
});




}
/// @nodoc
class _$TermuxKeyCopyWithImpl<$Res>
    implements $TermuxKeyCopyWith<$Res> {
  _$TermuxKeyCopyWithImpl(this._self, this._then);

  final TermuxKey _self;
  final $Res Function(TermuxKey) _then;

/// Create a copy of TermuxKey
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? publicKey = null,Object? renewAfter = freezed,Object? revoked = null,}) {
  return _then(TermuxKey(
publicKey: null == publicKey ? _self.publicKey : publicKey // ignore: cast_nullable_to_non_nullable
as String,renewAfter: freezed == renewAfter ? _self.renewAfter : renewAfter // ignore: cast_nullable_to_non_nullable
as int?,revoked: null == revoked ? _self.revoked : revoked // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [TermuxKey].
extension TermuxKeyPatterns on TermuxKey {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TermuxKey value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TermuxKey() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TermuxKey value)  $default,){
final _that = this;
switch (_that) {
case _TermuxKey():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TermuxKey value)?  $default,){
final _that = this;
switch (_that) {
case _TermuxKey() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String publicKey,  int? renewAfter,  bool revoked)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TermuxKey() when $default != null:
return $default(_that.publicKey,_that.renewAfter,_that.revoked);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String publicKey,  int? renewAfter,  bool revoked)  $default,) {final _that = this;
switch (_that) {
case _TermuxKey():
return $default(_that.publicKey,_that.renewAfter,_that.revoked);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String publicKey,  int? renewAfter,  bool revoked)?  $default,) {final _that = this;
switch (_that) {
case _TermuxKey() when $default != null:
return $default(_that.publicKey,_that.renewAfter,_that.revoked);case _:
  return null;

}
}

}

/// @nodoc


class _TermuxKey extends TermuxKey {
  const _TermuxKey({required this.publicKey, this.renewAfter, this.revoked = false}): super._();
  

@override final  String publicKey;
@override final  int? renewAfter;
@override@JsonKey() final  bool revoked;

/// Create a copy of TermuxKey
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TermuxKeyCopyWith<_TermuxKey> get copyWith => __$TermuxKeyCopyWithImpl<_TermuxKey>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _TermuxKey&&(identical(other.publicKey, publicKey) || other.publicKey == publicKey)&&(identical(other.renewAfter, renewAfter) || other.renewAfter == renewAfter)&&(identical(other.revoked, revoked) || other.revoked == revoked));
}


@override
int get hashCode {
    return Object.hash(runtimeType,publicKey,renewAfter,revoked);
}

@override
String toString() {
    return 'TermuxKey(publicKey: $publicKey, renewAfter: $renewAfter, revoked: $revoked)';
}


}

/// @nodoc
abstract mixin class _$TermuxKeyCopyWith<$Res> implements $TermuxKeyCopyWith<$Res> {
  factory _$TermuxKeyCopyWith(_TermuxKey value, $Res Function(_TermuxKey) _then) = __$TermuxKeyCopyWithImpl;
@override @useResult
$Res call({
 String publicKey, int? renewAfter, bool revoked
});




}
/// @nodoc
class __$TermuxKeyCopyWithImpl<$Res>
    implements _$TermuxKeyCopyWith<$Res> {
  __$TermuxKeyCopyWithImpl(this._self, this._then);

  final _TermuxKey _self;
  final $Res Function(_TermuxKey) _then;

/// Create a copy of TermuxKey
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? publicKey = null,Object? renewAfter = freezed,Object? revoked = null,}) {
  return _then(_TermuxKey(
publicKey: null == publicKey ? _self.publicKey : publicKey // ignore: cast_nullable_to_non_nullable
as String,renewAfter: freezed == renewAfter ? _self.renewAfter : renewAfter // ignore: cast_nullable_to_non_nullable
as int?,revoked: null == revoked ? _self.revoked : revoked // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
