// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'served.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Served {

 String get address; String get name; String get url;
/// Create a copy of Served
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ServedCopyWith<Served> get copyWith => _$ServedCopyWithImpl<Served>(this as Served, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Served;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Served&&(identical(other.address, _this.address) || other.address == _this.address)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.url, _this.url) || other.url == _this.url));
}


@override
int get hashCode {
  final _this = this as Served;
  return Object.hash(runtimeType,_this.address,_this.name,_this.url);
}

@override
String toString() {
  final _this = this as Served;
  return 'Served(address: ${_this.address}, name: ${_this.name}, url: ${_this.url})';
}


}

/// @nodoc
abstract mixin class $ServedCopyWith<$Res>  {
  factory $ServedCopyWith(Served value, $Res Function(Served) _then) = _$ServedCopyWithImpl;
@useResult
$Res call({
 String address, String name, String url
});




}
/// @nodoc
class _$ServedCopyWithImpl<$Res>
    implements $ServedCopyWith<$Res> {
  _$ServedCopyWithImpl(this._self, this._then);

  final Served _self;
  final $Res Function(Served) _then;

/// Create a copy of Served
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? address = null,Object? name = null,Object? url = null,}) {
  return _then(Served(
address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,url: null == url ? _self.url : url // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [Served].
extension ServedPatterns on Served {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Served value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Served() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Served value)  $default,){
final _that = this;
switch (_that) {
case _Served():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Served value)?  $default,){
final _that = this;
switch (_that) {
case _Served() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String address,  String name,  String url)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Served() when $default != null:
return $default(_that.address,_that.name,_that.url);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String address,  String name,  String url)  $default,) {final _that = this;
switch (_that) {
case _Served():
return $default(_that.address,_that.name,_that.url);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String address,  String name,  String url)?  $default,) {final _that = this;
switch (_that) {
case _Served() when $default != null:
return $default(_that.address,_that.name,_that.url);case _:
  return null;

}
}

}

/// @nodoc


class _Served extends Served {
  const _Served({required this.address, required this.name, required this.url}): super._();
  

@override final  String address;
@override final  String name;
@override final  String url;

/// Create a copy of Served
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ServedCopyWith<_Served> get copyWith => __$ServedCopyWithImpl<_Served>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Served&&(identical(other.address, address) || other.address == address)&&(identical(other.name, name) || other.name == name)&&(identical(other.url, url) || other.url == url));
}


@override
int get hashCode {
    return Object.hash(runtimeType,address,name,url);
}

@override
String toString() {
    return 'Served(address: $address, name: $name, url: $url)';
}


}

/// @nodoc
abstract mixin class _$ServedCopyWith<$Res> implements $ServedCopyWith<$Res> {
  factory _$ServedCopyWith(_Served value, $Res Function(_Served) _then) = __$ServedCopyWithImpl;
@override @useResult
$Res call({
 String address, String name, String url
});




}
/// @nodoc
class __$ServedCopyWithImpl<$Res>
    implements _$ServedCopyWith<$Res> {
  __$ServedCopyWithImpl(this._self, this._then);

  final _Served _self;
  final $Res Function(_Served) _then;

/// Create a copy of Served
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? address = null,Object? name = null,Object? url = null,}) {
  return _then(_Served(
address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,url: null == url ? _self.url : url // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
