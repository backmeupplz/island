// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'exit.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$OfferedExit {

 String get address; String get name; String get resolver; bool get throughHome;
/// Create a copy of OfferedExit
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$OfferedExitCopyWith<OfferedExit> get copyWith => _$OfferedExitCopyWithImpl<OfferedExit>(this as OfferedExit, _$identity);

  /// Serializes this OfferedExit to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as OfferedExit;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OfferedExit&&(identical(other.address, _this.address) || other.address == _this.address)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.resolver, _this.resolver) || other.resolver == _this.resolver)&&(identical(other.throughHome, _this.throughHome) || other.throughHome == _this.throughHome));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as OfferedExit;
  return Object.hash(runtimeType,_this.address,_this.name,_this.resolver,_this.throughHome);
}

@override
String toString() {
  final _this = this as OfferedExit;
  return 'OfferedExit(address: ${_this.address}, name: ${_this.name}, resolver: ${_this.resolver}, throughHome: ${_this.throughHome})';
}


}

/// @nodoc
abstract mixin class $OfferedExitCopyWith<$Res>  {
  factory $OfferedExitCopyWith(OfferedExit value, $Res Function(OfferedExit) _then) = _$OfferedExitCopyWithImpl;
@useResult
$Res call({
 String address, String name, String resolver, bool throughHome
});




}
/// @nodoc
class _$OfferedExitCopyWithImpl<$Res>
    implements $OfferedExitCopyWith<$Res> {
  _$OfferedExitCopyWithImpl(this._self, this._then);

  final OfferedExit _self;
  final $Res Function(OfferedExit) _then;

/// Create a copy of OfferedExit
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? address = null,Object? name = null,Object? resolver = null,Object? throughHome = null,}) {
  return _then(OfferedExit(
address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,resolver: null == resolver ? _self.resolver : resolver // ignore: cast_nullable_to_non_nullable
as String,throughHome: null == throughHome ? _self.throughHome : throughHome // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [OfferedExit].
extension OfferedExitPatterns on OfferedExit {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _OfferedExit value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _OfferedExit() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _OfferedExit value)  $default,){
final _that = this;
switch (_that) {
case _OfferedExit():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _OfferedExit value)?  $default,){
final _that = this;
switch (_that) {
case _OfferedExit() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String address,  String name,  String resolver,  bool throughHome)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _OfferedExit() when $default != null:
return $default(_that.address,_that.name,_that.resolver,_that.throughHome);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String address,  String name,  String resolver,  bool throughHome)  $default,) {final _that = this;
switch (_that) {
case _OfferedExit():
return $default(_that.address,_that.name,_that.resolver,_that.throughHome);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String address,  String name,  String resolver,  bool throughHome)?  $default,) {final _that = this;
switch (_that) {
case _OfferedExit() when $default != null:
return $default(_that.address,_that.name,_that.resolver,_that.throughHome);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _OfferedExit extends OfferedExit {
  const _OfferedExit({required this.address, required this.name, this.resolver = "", this.throughHome = false}): super._();
  factory _OfferedExit.fromJson(Map<String, dynamic> json) => _$OfferedExitFromJson(json);

@override final  String address;
@override final  String name;
@override@JsonKey() final  String resolver;
@override@JsonKey() final  bool throughHome;

/// Create a copy of OfferedExit
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$OfferedExitCopyWith<_OfferedExit> get copyWith => __$OfferedExitCopyWithImpl<_OfferedExit>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$OfferedExitToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _OfferedExit&&(identical(other.address, address) || other.address == address)&&(identical(other.name, name) || other.name == name)&&(identical(other.resolver, resolver) || other.resolver == resolver)&&(identical(other.throughHome, throughHome) || other.throughHome == throughHome));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,address,name,resolver,throughHome);
}

@override
String toString() {
    return 'OfferedExit(address: $address, name: $name, resolver: $resolver, throughHome: $throughHome)';
}


}

/// @nodoc
abstract mixin class _$OfferedExitCopyWith<$Res> implements $OfferedExitCopyWith<$Res> {
  factory _$OfferedExitCopyWith(_OfferedExit value, $Res Function(_OfferedExit) _then) = __$OfferedExitCopyWithImpl;
@override @useResult
$Res call({
 String address, String name, String resolver, bool throughHome
});




}
/// @nodoc
class __$OfferedExitCopyWithImpl<$Res>
    implements _$OfferedExitCopyWith<$Res> {
  __$OfferedExitCopyWithImpl(this._self, this._then);

  final _OfferedExit _self;
  final $Res Function(_OfferedExit) _then;

/// Create a copy of OfferedExit
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? address = null,Object? name = null,Object? resolver = null,Object? throughHome = null,}) {
  return _then(_OfferedExit(
address: null == address ? _self.address : address // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,resolver: null == resolver ? _self.resolver : resolver // ignore: cast_nullable_to_non_nullable
as String,throughHome: null == throughHome ? _self.throughHome : throughHome // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}


/// @nodoc
mixin _$ChosenExit {

 OfferedExit get offered; bool get lan; IList<String> get edge;
/// Create a copy of ChosenExit
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChosenExitCopyWith<ChosenExit> get copyWith => _$ChosenExitCopyWithImpl<ChosenExit>(this as ChosenExit, _$identity);

  /// Serializes this ChosenExit to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as ChosenExit;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ChosenExit&&(identical(other.offered, _this.offered) || other.offered == _this.offered)&&(identical(other.lan, _this.lan) || other.lan == _this.lan)&&const DeepCollectionEquality().equals(other.edge, _this.edge));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as ChosenExit;
  return Object.hash(runtimeType,_this.offered,_this.lan,const DeepCollectionEquality().hash(_this.edge));
}

@override
String toString() {
  final _this = this as ChosenExit;
  return 'ChosenExit(offered: ${_this.offered}, lan: ${_this.lan}, edge: ${_this.edge})';
}


}

/// @nodoc
abstract mixin class $ChosenExitCopyWith<$Res>  {
  factory $ChosenExitCopyWith(ChosenExit value, $Res Function(ChosenExit) _then) = _$ChosenExitCopyWithImpl;
@useResult
$Res call({
 OfferedExit offered, bool lan, IList<String> edge
});


$OfferedExitCopyWith<$Res> get offered;

}
/// @nodoc
class _$ChosenExitCopyWithImpl<$Res>
    implements $ChosenExitCopyWith<$Res> {
  _$ChosenExitCopyWithImpl(this._self, this._then);

  final ChosenExit _self;
  final $Res Function(ChosenExit) _then;

/// Create a copy of ChosenExit
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? offered = null,Object? lan = null,Object? edge = null,}) {
  return _then(ChosenExit(
offered: null == offered ? _self.offered : offered // ignore: cast_nullable_to_non_nullable
as OfferedExit,lan: null == lan ? _self.lan : lan // ignore: cast_nullable_to_non_nullable
as bool,edge: null == edge ? _self.edge : edge // ignore: cast_nullable_to_non_nullable
as IList<String>,
  ));
}
/// Create a copy of ChosenExit
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$OfferedExitCopyWith<$Res> get offered {
  
  return $OfferedExitCopyWith<$Res>(_self.offered, (value) {
    return _then(_self.copyWith(offered: value));
  });
}
}


/// Adds pattern-matching-related methods to [ChosenExit].
extension ChosenExitPatterns on ChosenExit {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ChosenExit value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ChosenExit() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ChosenExit value)  $default,){
final _that = this;
switch (_that) {
case _ChosenExit():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ChosenExit value)?  $default,){
final _that = this;
switch (_that) {
case _ChosenExit() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( OfferedExit offered,  bool lan,  IList<String> edge)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ChosenExit() when $default != null:
return $default(_that.offered,_that.lan,_that.edge);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( OfferedExit offered,  bool lan,  IList<String> edge)  $default,) {final _that = this;
switch (_that) {
case _ChosenExit():
return $default(_that.offered,_that.lan,_that.edge);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( OfferedExit offered,  bool lan,  IList<String> edge)?  $default,) {final _that = this;
switch (_that) {
case _ChosenExit() when $default != null:
return $default(_that.offered,_that.lan,_that.edge);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _ChosenExit extends ChosenExit {
  const _ChosenExit({required this.offered, this.lan = false, this.edge = const IListConst<String>([])}): super._();
  factory _ChosenExit.fromJson(Map<String, dynamic> json) => _$ChosenExitFromJson(json);

@override final  OfferedExit offered;
@override@JsonKey() final  bool lan;
@override@JsonKey() final  IList<String> edge;

/// Create a copy of ChosenExit
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ChosenExitCopyWith<_ChosenExit> get copyWith => __$ChosenExitCopyWithImpl<_ChosenExit>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$ChosenExitToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ChosenExit&&(identical(other.offered, offered) || other.offered == offered)&&(identical(other.lan, lan) || other.lan == lan)&&const DeepCollectionEquality().equals(other.edge, edge));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,offered,lan,const DeepCollectionEquality().hash(edge));
}

@override
String toString() {
    return 'ChosenExit(offered: $offered, lan: $lan, edge: $edge)';
}


}

/// @nodoc
abstract mixin class _$ChosenExitCopyWith<$Res> implements $ChosenExitCopyWith<$Res> {
  factory _$ChosenExitCopyWith(_ChosenExit value, $Res Function(_ChosenExit) _then) = __$ChosenExitCopyWithImpl;
@override @useResult
$Res call({
 OfferedExit offered, bool lan, IList<String> edge
});


@override $OfferedExitCopyWith<$Res> get offered;

}
/// @nodoc
class __$ChosenExitCopyWithImpl<$Res>
    implements _$ChosenExitCopyWith<$Res> {
  __$ChosenExitCopyWithImpl(this._self, this._then);

  final _ChosenExit _self;
  final $Res Function(_ChosenExit) _then;

/// Create a copy of ChosenExit
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? offered = null,Object? lan = null,Object? edge = null,}) {
  return _then(_ChosenExit(
offered: null == offered ? _self.offered : offered // ignore: cast_nullable_to_non_nullable
as OfferedExit,lan: null == lan ? _self.lan : lan // ignore: cast_nullable_to_non_nullable
as bool,edge: null == edge ? _self.edge : edge // ignore: cast_nullable_to_non_nullable
as IList<String>,
  ));
}

/// Create a copy of ChosenExit
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$OfferedExitCopyWith<$Res> get offered {
  
  return $OfferedExitCopyWith<$Res>(_self.offered, (value) {
    return _then(_self.copyWith(offered: value));
  });
}
}

// dart format on
