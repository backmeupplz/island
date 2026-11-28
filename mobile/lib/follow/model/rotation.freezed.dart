// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'rotation.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Rotation {

 String? get fallback; DateTime? get switched; IList<String> get cycle;
/// Create a copy of Rotation
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RotationCopyWith<Rotation> get copyWith => _$RotationCopyWithImpl<Rotation>(this as Rotation, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Rotation;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Rotation&&(identical(other.fallback, _this.fallback) || other.fallback == _this.fallback)&&(identical(other.switched, _this.switched) || other.switched == _this.switched)&&const DeepCollectionEquality().equals(other.cycle, _this.cycle));
}


@override
int get hashCode {
  final _this = this as Rotation;
  return Object.hash(runtimeType,_this.fallback,_this.switched,const DeepCollectionEquality().hash(_this.cycle));
}

@override
String toString() {
  final _this = this as Rotation;
  return 'Rotation(fallback: ${_this.fallback}, switched: ${_this.switched}, cycle: ${_this.cycle})';
}


}

/// @nodoc
abstract mixin class $RotationCopyWith<$Res>  {
  factory $RotationCopyWith(Rotation value, $Res Function(Rotation) _then) = _$RotationCopyWithImpl;
@useResult
$Res call({
 String? fallback, DateTime? switched, IList<String> cycle
});




}
/// @nodoc
class _$RotationCopyWithImpl<$Res>
    implements $RotationCopyWith<$Res> {
  _$RotationCopyWithImpl(this._self, this._then);

  final Rotation _self;
  final $Res Function(Rotation) _then;

/// Create a copy of Rotation
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? fallback = freezed,Object? switched = freezed,Object? cycle = null,}) {
  return _then(Rotation(
fallback: freezed == fallback ? _self.fallback : fallback // ignore: cast_nullable_to_non_nullable
as String?,switched: freezed == switched ? _self.switched : switched // ignore: cast_nullable_to_non_nullable
as DateTime?,cycle: null == cycle ? _self.cycle : cycle // ignore: cast_nullable_to_non_nullable
as IList<String>,
  ));
}

}


/// Adds pattern-matching-related methods to [Rotation].
extension RotationPatterns on Rotation {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Rotation value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Rotation() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Rotation value)  $default,){
final _that = this;
switch (_that) {
case _Rotation():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Rotation value)?  $default,){
final _that = this;
switch (_that) {
case _Rotation() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String? fallback,  DateTime? switched,  IList<String> cycle)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Rotation() when $default != null:
return $default(_that.fallback,_that.switched,_that.cycle);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String? fallback,  DateTime? switched,  IList<String> cycle)  $default,) {final _that = this;
switch (_that) {
case _Rotation():
return $default(_that.fallback,_that.switched,_that.cycle);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String? fallback,  DateTime? switched,  IList<String> cycle)?  $default,) {final _that = this;
switch (_that) {
case _Rotation() when $default != null:
return $default(_that.fallback,_that.switched,_that.cycle);case _:
  return null;

}
}

}

/// @nodoc


class _Rotation extends Rotation {
  const _Rotation({this.fallback, this.switched, this.cycle = const IListConst<String>([])}): super._();
  

@override final  String? fallback;
@override final  DateTime? switched;
@override@JsonKey() final  IList<String> cycle;

/// Create a copy of Rotation
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$RotationCopyWith<_Rotation> get copyWith => __$RotationCopyWithImpl<_Rotation>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Rotation&&(identical(other.fallback, fallback) || other.fallback == fallback)&&(identical(other.switched, switched) || other.switched == switched)&&const DeepCollectionEquality().equals(other.cycle, cycle));
}


@override
int get hashCode {
    return Object.hash(runtimeType,fallback,switched,const DeepCollectionEquality().hash(cycle));
}

@override
String toString() {
    return 'Rotation(fallback: $fallback, switched: $switched, cycle: $cycle)';
}


}

/// @nodoc
abstract mixin class _$RotationCopyWith<$Res> implements $RotationCopyWith<$Res> {
  factory _$RotationCopyWith(_Rotation value, $Res Function(_Rotation) _then) = __$RotationCopyWithImpl;
@override @useResult
$Res call({
 String? fallback, DateTime? switched, IList<String> cycle
});




}
/// @nodoc
class __$RotationCopyWithImpl<$Res>
    implements _$RotationCopyWith<$Res> {
  __$RotationCopyWithImpl(this._self, this._then);

  final _Rotation _self;
  final $Res Function(_Rotation) _then;

/// Create a copy of Rotation
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? fallback = freezed,Object? switched = freezed,Object? cycle = null,}) {
  return _then(_Rotation(
fallback: freezed == fallback ? _self.fallback : fallback // ignore: cast_nullable_to_non_nullable
as String?,switched: freezed == switched ? _self.switched : switched // ignore: cast_nullable_to_non_nullable
as DateTime?,cycle: null == cycle ? _self.cycle : cycle // ignore: cast_nullable_to_non_nullable
as IList<String>,
  ));
}


}

/// @nodoc
mixin _$Rotated {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is Rotated);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Rotated()';
}


}

/// @nodoc
class $RotatedCopyWith<$Res>  {
$RotatedCopyWith(Rotated _, $Res Function(Rotated) __);
}


/// Adds pattern-matching-related methods to [Rotated].
extension RotatedPatterns on Rotated {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( RotatedConfirmed value)?  confirmed,TResult Function( RotatedRefused value)?  refused,TResult Function( RotatedUnanswered value)?  unanswered,required TResult orElse(),}){
final _that = this;
switch (_that) {
case RotatedConfirmed() when confirmed != null:
return confirmed(_that);case RotatedRefused() when refused != null:
return refused(_that);case RotatedUnanswered() when unanswered != null:
return unanswered(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( RotatedConfirmed value)  confirmed,required TResult Function( RotatedRefused value)  refused,required TResult Function( RotatedUnanswered value)  unanswered,}){
final _that = this;
switch (_that) {
case RotatedConfirmed():
return confirmed(_that);case RotatedRefused():
return refused(_that);case RotatedUnanswered():
return unanswered(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( RotatedConfirmed value)?  confirmed,TResult? Function( RotatedRefused value)?  refused,TResult? Function( RotatedUnanswered value)?  unanswered,}){
final _that = this;
switch (_that) {
case RotatedConfirmed() when confirmed != null:
return confirmed(_that);case RotatedRefused() when refused != null:
return refused(_that);case RotatedUnanswered() when unanswered != null:
return unanswered(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String key)?  confirmed,TResult Function()?  refused,TResult Function( String key)?  unanswered,required TResult orElse(),}) {final _that = this;
switch (_that) {
case RotatedConfirmed() when confirmed != null:
return confirmed(_that.key);case RotatedRefused() when refused != null:
return refused();case RotatedUnanswered() when unanswered != null:
return unanswered(_that.key);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String key)  confirmed,required TResult Function()  refused,required TResult Function( String key)  unanswered,}) {final _that = this;
switch (_that) {
case RotatedConfirmed():
return confirmed(_that.key);case RotatedRefused():
return refused();case RotatedUnanswered():
return unanswered(_that.key);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String key)?  confirmed,TResult? Function()?  refused,TResult? Function( String key)?  unanswered,}) {final _that = this;
switch (_that) {
case RotatedConfirmed() when confirmed != null:
return confirmed(_that.key);case RotatedRefused() when refused != null:
return refused();case RotatedUnanswered() when unanswered != null:
return unanswered(_that.key);case _:
  return null;

}
}

}

/// @nodoc


class RotatedConfirmed implements Rotated {
  const RotatedConfirmed(this.key);
  

 final  String key;

/// Create a copy of Rotated
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RotatedConfirmedCopyWith<RotatedConfirmed> get copyWith => _$RotatedConfirmedCopyWithImpl<RotatedConfirmed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RotatedConfirmed&&(identical(other.key, key) || other.key == key));
}


@override
int get hashCode {
    return Object.hash(runtimeType,key);
}

@override
String toString() {
    return 'Rotated.confirmed(key: $key)';
}


}

/// @nodoc
abstract mixin class $RotatedConfirmedCopyWith<$Res> implements $RotatedCopyWith<$Res> {
  factory $RotatedConfirmedCopyWith(RotatedConfirmed value, $Res Function(RotatedConfirmed) _then) = _$RotatedConfirmedCopyWithImpl;
@useResult
$Res call({
 String key
});




}
/// @nodoc
class _$RotatedConfirmedCopyWithImpl<$Res>
    implements $RotatedConfirmedCopyWith<$Res> {
  _$RotatedConfirmedCopyWithImpl(this._self, this._then);

  final RotatedConfirmed _self;
  final $Res Function(RotatedConfirmed) _then;

/// Create a copy of Rotated
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? key = null,}) {
  return _then(RotatedConfirmed(
null == key ? _self.key : key // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class RotatedRefused implements Rotated {
  const RotatedRefused();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RotatedRefused);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Rotated.refused()';
}


}




/// @nodoc


class RotatedUnanswered implements Rotated {
  const RotatedUnanswered(this.key);
  

 final  String key;

/// Create a copy of Rotated
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RotatedUnansweredCopyWith<RotatedUnanswered> get copyWith => _$RotatedUnansweredCopyWithImpl<RotatedUnanswered>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RotatedUnanswered&&(identical(other.key, key) || other.key == key));
}


@override
int get hashCode {
    return Object.hash(runtimeType,key);
}

@override
String toString() {
    return 'Rotated.unanswered(key: $key)';
}


}

/// @nodoc
abstract mixin class $RotatedUnansweredCopyWith<$Res> implements $RotatedCopyWith<$Res> {
  factory $RotatedUnansweredCopyWith(RotatedUnanswered value, $Res Function(RotatedUnanswered) _then) = _$RotatedUnansweredCopyWithImpl;
@useResult
$Res call({
 String key
});




}
/// @nodoc
class _$RotatedUnansweredCopyWithImpl<$Res>
    implements $RotatedUnansweredCopyWith<$Res> {
  _$RotatedUnansweredCopyWithImpl(this._self, this._then);

  final RotatedUnanswered _self;
  final $Res Function(RotatedUnanswered) _then;

/// Create a copy of Rotated
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? key = null,}) {
  return _then(RotatedUnanswered(
null == key ? _self.key : key // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
