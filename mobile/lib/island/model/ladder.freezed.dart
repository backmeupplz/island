// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'ladder.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Ladder {

 IList<String> get tries; String get rest;
/// Create a copy of Ladder
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LadderCopyWith<Ladder> get copyWith => _$LadderCopyWithImpl<Ladder>(this as Ladder, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Ladder;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Ladder&&const DeepCollectionEquality().equals(other.tries, _this.tries)&&(identical(other.rest, _this.rest) || other.rest == _this.rest));
}


@override
int get hashCode {
  final _this = this as Ladder;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.tries),_this.rest);
}

@override
String toString() {
  final _this = this as Ladder;
  return 'Ladder(tries: ${_this.tries}, rest: ${_this.rest})';
}


}

/// @nodoc
abstract mixin class $LadderCopyWith<$Res>  {
  factory $LadderCopyWith(Ladder value, $Res Function(Ladder) _then) = _$LadderCopyWithImpl;
@useResult
$Res call({
 IList<String> tries, String rest
});




}
/// @nodoc
class _$LadderCopyWithImpl<$Res>
    implements $LadderCopyWith<$Res> {
  _$LadderCopyWithImpl(this._self, this._then);

  final Ladder _self;
  final $Res Function(Ladder) _then;

/// Create a copy of Ladder
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? tries = null,Object? rest = null,}) {
  return _then(Ladder(
tries: null == tries ? _self.tries : tries // ignore: cast_nullable_to_non_nullable
as IList<String>,rest: null == rest ? _self.rest : rest // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [Ladder].
extension LadderPatterns on Ladder {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Ladder value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Ladder() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Ladder value)  $default,){
final _that = this;
switch (_that) {
case _Ladder():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Ladder value)?  $default,){
final _that = this;
switch (_that) {
case _Ladder() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( IList<String> tries,  String rest)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Ladder() when $default != null:
return $default(_that.tries,_that.rest);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( IList<String> tries,  String rest)  $default,) {final _that = this;
switch (_that) {
case _Ladder():
return $default(_that.tries,_that.rest);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( IList<String> tries,  String rest)?  $default,) {final _that = this;
switch (_that) {
case _Ladder() when $default != null:
return $default(_that.tries,_that.rest);case _:
  return null;

}
}

}

/// @nodoc


class _Ladder extends Ladder {
  const _Ladder({required this.tries, required this.rest}): super._();
  

@override final  IList<String> tries;
@override final  String rest;

/// Create a copy of Ladder
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$LadderCopyWith<_Ladder> get copyWith => __$LadderCopyWithImpl<_Ladder>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Ladder&&const DeepCollectionEquality().equals(other.tries, tries)&&(identical(other.rest, rest) || other.rest == rest));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(tries),rest);
}

@override
String toString() {
    return 'Ladder(tries: $tries, rest: $rest)';
}


}

/// @nodoc
abstract mixin class _$LadderCopyWith<$Res> implements $LadderCopyWith<$Res> {
  factory _$LadderCopyWith(_Ladder value, $Res Function(_Ladder) _then) = __$LadderCopyWithImpl;
@override @useResult
$Res call({
 IList<String> tries, String rest
});




}
/// @nodoc
class __$LadderCopyWithImpl<$Res>
    implements _$LadderCopyWith<$Res> {
  __$LadderCopyWithImpl(this._self, this._then);

  final _Ladder _self;
  final $Res Function(_Ladder) _then;

/// Create a copy of Ladder
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? tries = null,Object? rest = null,}) {
  return _then(_Ladder(
tries: null == tries ? _self.tries : tries // ignore: cast_nullable_to_non_nullable
as IList<String>,rest: null == rest ? _self.rest : rest // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$Trial {

 Ladder get ladder; int get index; DateTime get since; bool get backstopped;
/// Create a copy of Trial
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TrialCopyWith<Trial> get copyWith => _$TrialCopyWithImpl<Trial>(this as Trial, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as Trial;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Trial&&(identical(other.ladder, _this.ladder) || other.ladder == _this.ladder)&&(identical(other.index, _this.index) || other.index == _this.index)&&(identical(other.since, _this.since) || other.since == _this.since)&&(identical(other.backstopped, _this.backstopped) || other.backstopped == _this.backstopped));
}


@override
int get hashCode {
  final _this = this as Trial;
  return Object.hash(runtimeType,_this.ladder,_this.index,_this.since,_this.backstopped);
}

@override
String toString() {
  final _this = this as Trial;
  return 'Trial(ladder: ${_this.ladder}, index: ${_this.index}, since: ${_this.since}, backstopped: ${_this.backstopped})';
}


}

/// @nodoc
abstract mixin class $TrialCopyWith<$Res>  {
  factory $TrialCopyWith(Trial value, $Res Function(Trial) _then) = _$TrialCopyWithImpl;
@useResult
$Res call({
 Ladder ladder, int index, DateTime since, bool backstopped
});


$LadderCopyWith<$Res> get ladder;

}
/// @nodoc
class _$TrialCopyWithImpl<$Res>
    implements $TrialCopyWith<$Res> {
  _$TrialCopyWithImpl(this._self, this._then);

  final Trial _self;
  final $Res Function(Trial) _then;

/// Create a copy of Trial
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? ladder = null,Object? index = null,Object? since = null,Object? backstopped = null,}) {
  return _then(Trial(
ladder: null == ladder ? _self.ladder : ladder // ignore: cast_nullable_to_non_nullable
as Ladder,index: null == index ? _self.index : index // ignore: cast_nullable_to_non_nullable
as int,since: null == since ? _self.since : since // ignore: cast_nullable_to_non_nullable
as DateTime,backstopped: null == backstopped ? _self.backstopped : backstopped // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}
/// Create a copy of Trial
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$LadderCopyWith<$Res> get ladder {
  
  return $LadderCopyWith<$Res>(_self.ladder, (value) {
    return _then(_self.copyWith(ladder: value));
  });
}
}


/// Adds pattern-matching-related methods to [Trial].
extension TrialPatterns on Trial {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Trial value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Trial() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Trial value)  $default,){
final _that = this;
switch (_that) {
case _Trial():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Trial value)?  $default,){
final _that = this;
switch (_that) {
case _Trial() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( Ladder ladder,  int index,  DateTime since,  bool backstopped)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Trial() when $default != null:
return $default(_that.ladder,_that.index,_that.since,_that.backstopped);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( Ladder ladder,  int index,  DateTime since,  bool backstopped)  $default,) {final _that = this;
switch (_that) {
case _Trial():
return $default(_that.ladder,_that.index,_that.since,_that.backstopped);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( Ladder ladder,  int index,  DateTime since,  bool backstopped)?  $default,) {final _that = this;
switch (_that) {
case _Trial() when $default != null:
return $default(_that.ladder,_that.index,_that.since,_that.backstopped);case _:
  return null;

}
}

}

/// @nodoc


class _Trial extends Trial {
  const _Trial({required this.ladder, required this.index, required this.since, this.backstopped = false}): super._();
  

@override final  Ladder ladder;
@override final  int index;
@override final  DateTime since;
@override@JsonKey() final  bool backstopped;

/// Create a copy of Trial
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TrialCopyWith<_Trial> get copyWith => __$TrialCopyWithImpl<_Trial>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Trial&&(identical(other.ladder, ladder) || other.ladder == ladder)&&(identical(other.index, index) || other.index == index)&&(identical(other.since, since) || other.since == since)&&(identical(other.backstopped, backstopped) || other.backstopped == backstopped));
}


@override
int get hashCode {
    return Object.hash(runtimeType,ladder,index,since,backstopped);
}

@override
String toString() {
    return 'Trial(ladder: $ladder, index: $index, since: $since, backstopped: $backstopped)';
}


}

/// @nodoc
abstract mixin class _$TrialCopyWith<$Res> implements $TrialCopyWith<$Res> {
  factory _$TrialCopyWith(_Trial value, $Res Function(_Trial) _then) = __$TrialCopyWithImpl;
@override @useResult
$Res call({
 Ladder ladder, int index, DateTime since, bool backstopped
});


@override $LadderCopyWith<$Res> get ladder;

}
/// @nodoc
class __$TrialCopyWithImpl<$Res>
    implements _$TrialCopyWith<$Res> {
  __$TrialCopyWithImpl(this._self, this._then);

  final _Trial _self;
  final $Res Function(_Trial) _then;

/// Create a copy of Trial
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? ladder = null,Object? index = null,Object? since = null,Object? backstopped = null,}) {
  return _then(_Trial(
ladder: null == ladder ? _self.ladder : ladder // ignore: cast_nullable_to_non_nullable
as Ladder,index: null == index ? _self.index : index // ignore: cast_nullable_to_non_nullable
as int,since: null == since ? _self.since : since // ignore: cast_nullable_to_non_nullable
as DateTime,backstopped: null == backstopped ? _self.backstopped : backstopped // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

/// Create a copy of Trial
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$LadderCopyWith<$Res> get ladder {
  
  return $LadderCopyWith<$Res>(_self.ladder, (value) {
    return _then(_self.copyWith(ladder: value));
  });
}
}

// dart format on
