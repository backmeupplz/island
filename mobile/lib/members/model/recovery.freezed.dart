// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'recovery.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Recovery {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is Recovery);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Recovery()';
}


}

/// @nodoc
class $RecoveryCopyWith<$Res>  {
$RecoveryCopyWith(Recovery _, $Res Function(Recovery) __);
}


/// Adds pattern-matching-related methods to [Recovery].
extension RecoveryPatterns on Recovery {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( RecoveryIdle value)?  idle,TResult Function( RecoveryShown value)?  shown,TResult Function( RecoverySaving value)?  saving,TResult Function( RecoveryFailed value)?  failed,TResult Function( RecoveryDone value)?  done,required TResult orElse(),}){
final _that = this;
switch (_that) {
case RecoveryIdle() when idle != null:
return idle(_that);case RecoveryShown() when shown != null:
return shown(_that);case RecoverySaving() when saving != null:
return saving(_that);case RecoveryFailed() when failed != null:
return failed(_that);case RecoveryDone() when done != null:
return done(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( RecoveryIdle value)  idle,required TResult Function( RecoveryShown value)  shown,required TResult Function( RecoverySaving value)  saving,required TResult Function( RecoveryFailed value)  failed,required TResult Function( RecoveryDone value)  done,}){
final _that = this;
switch (_that) {
case RecoveryIdle():
return idle(_that);case RecoveryShown():
return shown(_that);case RecoverySaving():
return saving(_that);case RecoveryFailed():
return failed(_that);case RecoveryDone():
return done(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( RecoveryIdle value)?  idle,TResult? Function( RecoveryShown value)?  shown,TResult? Function( RecoverySaving value)?  saving,TResult? Function( RecoveryFailed value)?  failed,TResult? Function( RecoveryDone value)?  done,}){
final _that = this;
switch (_that) {
case RecoveryIdle() when idle != null:
return idle(_that);case RecoveryShown() when shown != null:
return shown(_that);case RecoverySaving() when saving != null:
return saving(_that);case RecoveryFailed() when failed != null:
return failed(_that);case RecoveryDone() when done != null:
return done(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  idle,TResult Function( IList<String> words)?  shown,TResult Function( IList<String> words)?  saving,TResult Function( IList<String> words,  String detail)?  failed,TResult Function( bool trusting,  String check)?  done,required TResult orElse(),}) {final _that = this;
switch (_that) {
case RecoveryIdle() when idle != null:
return idle();case RecoveryShown() when shown != null:
return shown(_that.words);case RecoverySaving() when saving != null:
return saving(_that.words);case RecoveryFailed() when failed != null:
return failed(_that.words,_that.detail);case RecoveryDone() when done != null:
return done(_that.trusting,_that.check);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  idle,required TResult Function( IList<String> words)  shown,required TResult Function( IList<String> words)  saving,required TResult Function( IList<String> words,  String detail)  failed,required TResult Function( bool trusting,  String check)  done,}) {final _that = this;
switch (_that) {
case RecoveryIdle():
return idle();case RecoveryShown():
return shown(_that.words);case RecoverySaving():
return saving(_that.words);case RecoveryFailed():
return failed(_that.words,_that.detail);case RecoveryDone():
return done(_that.trusting,_that.check);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  idle,TResult? Function( IList<String> words)?  shown,TResult? Function( IList<String> words)?  saving,TResult? Function( IList<String> words,  String detail)?  failed,TResult? Function( bool trusting,  String check)?  done,}) {final _that = this;
switch (_that) {
case RecoveryIdle() when idle != null:
return idle();case RecoveryShown() when shown != null:
return shown(_that.words);case RecoverySaving() when saving != null:
return saving(_that.words);case RecoveryFailed() when failed != null:
return failed(_that.words,_that.detail);case RecoveryDone() when done != null:
return done(_that.trusting,_that.check);case _:
  return null;

}
}

}

/// @nodoc


class RecoveryIdle implements Recovery {
  const RecoveryIdle();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryIdle);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Recovery.idle()';
}


}




/// @nodoc


class RecoveryShown implements Recovery {
  const RecoveryShown(this.words);
  

 final  IList<String> words;

/// Create a copy of Recovery
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RecoveryShownCopyWith<RecoveryShown> get copyWith => _$RecoveryShownCopyWithImpl<RecoveryShown>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryShown&&const DeepCollectionEquality().equals(other.words, words));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(words));
}

@override
String toString() {
    return 'Recovery.shown(words: $words)';
}


}

/// @nodoc
abstract mixin class $RecoveryShownCopyWith<$Res> implements $RecoveryCopyWith<$Res> {
  factory $RecoveryShownCopyWith(RecoveryShown value, $Res Function(RecoveryShown) _then) = _$RecoveryShownCopyWithImpl;
@useResult
$Res call({
 IList<String> words
});




}
/// @nodoc
class _$RecoveryShownCopyWithImpl<$Res>
    implements $RecoveryShownCopyWith<$Res> {
  _$RecoveryShownCopyWithImpl(this._self, this._then);

  final RecoveryShown _self;
  final $Res Function(RecoveryShown) _then;

/// Create a copy of Recovery
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? words = null,}) {
  return _then(RecoveryShown(
null == words ? _self.words : words // ignore: cast_nullable_to_non_nullable
as IList<String>,
  ));
}


}

/// @nodoc


class RecoverySaving implements Recovery {
  const RecoverySaving(this.words);
  

 final  IList<String> words;

/// Create a copy of Recovery
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RecoverySavingCopyWith<RecoverySaving> get copyWith => _$RecoverySavingCopyWithImpl<RecoverySaving>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoverySaving&&const DeepCollectionEquality().equals(other.words, words));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(words));
}

@override
String toString() {
    return 'Recovery.saving(words: $words)';
}


}

/// @nodoc
abstract mixin class $RecoverySavingCopyWith<$Res> implements $RecoveryCopyWith<$Res> {
  factory $RecoverySavingCopyWith(RecoverySaving value, $Res Function(RecoverySaving) _then) = _$RecoverySavingCopyWithImpl;
@useResult
$Res call({
 IList<String> words
});




}
/// @nodoc
class _$RecoverySavingCopyWithImpl<$Res>
    implements $RecoverySavingCopyWith<$Res> {
  _$RecoverySavingCopyWithImpl(this._self, this._then);

  final RecoverySaving _self;
  final $Res Function(RecoverySaving) _then;

/// Create a copy of Recovery
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? words = null,}) {
  return _then(RecoverySaving(
null == words ? _self.words : words // ignore: cast_nullable_to_non_nullable
as IList<String>,
  ));
}


}

/// @nodoc


class RecoveryFailed implements Recovery {
  const RecoveryFailed({required this.words, required this.detail});
  

 final  IList<String> words;
 final  String detail;

/// Create a copy of Recovery
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RecoveryFailedCopyWith<RecoveryFailed> get copyWith => _$RecoveryFailedCopyWithImpl<RecoveryFailed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryFailed&&const DeepCollectionEquality().equals(other.words, words)&&(identical(other.detail, detail) || other.detail == detail));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(words),detail);
}

@override
String toString() {
    return 'Recovery.failed(words: $words, detail: $detail)';
}


}

/// @nodoc
abstract mixin class $RecoveryFailedCopyWith<$Res> implements $RecoveryCopyWith<$Res> {
  factory $RecoveryFailedCopyWith(RecoveryFailed value, $Res Function(RecoveryFailed) _then) = _$RecoveryFailedCopyWithImpl;
@useResult
$Res call({
 IList<String> words, String detail
});




}
/// @nodoc
class _$RecoveryFailedCopyWithImpl<$Res>
    implements $RecoveryFailedCopyWith<$Res> {
  _$RecoveryFailedCopyWithImpl(this._self, this._then);

  final RecoveryFailed _self;
  final $Res Function(RecoveryFailed) _then;

/// Create a copy of Recovery
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? words = null,Object? detail = null,}) {
  return _then(RecoveryFailed(
words: null == words ? _self.words : words // ignore: cast_nullable_to_non_nullable
as IList<String>,detail: null == detail ? _self.detail : detail // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class RecoveryDone implements Recovery {
  const RecoveryDone({required this.trusting, required this.check});
  

 final  bool trusting;
 final  String check;

/// Create a copy of Recovery
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RecoveryDoneCopyWith<RecoveryDone> get copyWith => _$RecoveryDoneCopyWithImpl<RecoveryDone>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryDone&&(identical(other.trusting, trusting) || other.trusting == trusting)&&(identical(other.check, check) || other.check == check));
}


@override
int get hashCode {
    return Object.hash(runtimeType,trusting,check);
}

@override
String toString() {
    return 'Recovery.done(trusting: $trusting, check: $check)';
}


}

/// @nodoc
abstract mixin class $RecoveryDoneCopyWith<$Res> implements $RecoveryCopyWith<$Res> {
  factory $RecoveryDoneCopyWith(RecoveryDone value, $Res Function(RecoveryDone) _then) = _$RecoveryDoneCopyWithImpl;
@useResult
$Res call({
 bool trusting, String check
});




}
/// @nodoc
class _$RecoveryDoneCopyWithImpl<$Res>
    implements $RecoveryDoneCopyWith<$Res> {
  _$RecoveryDoneCopyWithImpl(this._self, this._then);

  final RecoveryDone _self;
  final $Res Function(RecoveryDone) _then;

/// Create a copy of Recovery
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? trusting = null,Object? check = null,}) {
  return _then(RecoveryDone(
trusting: null == trusting ? _self.trusting : trusting // ignore: cast_nullable_to_non_nullable
as bool,check: null == check ? _self.check : check // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$Recovering {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is Recovering);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Recovering()';
}


}

/// @nodoc
class $RecoveringCopyWith<$Res>  {
$RecoveringCopyWith(Recovering _, $Res Function(Recovering) __);
}


/// Adds pattern-matching-related methods to [Recovering].
extension RecoveringPatterns on Recovering {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( RecoveringIdle value)?  idle,TResult Function( RecoveringWorking value)?  working,TResult Function( RecoveringWrong value)?  wrong,TResult Function( RecoveringDone value)?  done,required TResult orElse(),}){
final _that = this;
switch (_that) {
case RecoveringIdle() when idle != null:
return idle(_that);case RecoveringWorking() when working != null:
return working(_that);case RecoveringWrong() when wrong != null:
return wrong(_that);case RecoveringDone() when done != null:
return done(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( RecoveringIdle value)  idle,required TResult Function( RecoveringWorking value)  working,required TResult Function( RecoveringWrong value)  wrong,required TResult Function( RecoveringDone value)  done,}){
final _that = this;
switch (_that) {
case RecoveringIdle():
return idle(_that);case RecoveringWorking():
return working(_that);case RecoveringWrong():
return wrong(_that);case RecoveringDone():
return done(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( RecoveringIdle value)?  idle,TResult? Function( RecoveringWorking value)?  working,TResult? Function( RecoveringWrong value)?  wrong,TResult? Function( RecoveringDone value)?  done,}){
final _that = this;
switch (_that) {
case RecoveringIdle() when idle != null:
return idle(_that);case RecoveringWorking() when working != null:
return working(_that);case RecoveringWrong() when wrong != null:
return wrong(_that);case RecoveringDone() when done != null:
return done(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  idle,TResult Function()?  working,TResult Function( String problem,  String? detail)?  wrong,TResult Function()?  done,required TResult orElse(),}) {final _that = this;
switch (_that) {
case RecoveringIdle() when idle != null:
return idle();case RecoveringWorking() when working != null:
return working();case RecoveringWrong() when wrong != null:
return wrong(_that.problem,_that.detail);case RecoveringDone() when done != null:
return done();case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  idle,required TResult Function()  working,required TResult Function( String problem,  String? detail)  wrong,required TResult Function()  done,}) {final _that = this;
switch (_that) {
case RecoveringIdle():
return idle();case RecoveringWorking():
return working();case RecoveringWrong():
return wrong(_that.problem,_that.detail);case RecoveringDone():
return done();}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  idle,TResult? Function()?  working,TResult? Function( String problem,  String? detail)?  wrong,TResult? Function()?  done,}) {final _that = this;
switch (_that) {
case RecoveringIdle() when idle != null:
return idle();case RecoveringWorking() when working != null:
return working();case RecoveringWrong() when wrong != null:
return wrong(_that.problem,_that.detail);case RecoveringDone() when done != null:
return done();case _:
  return null;

}
}

}

/// @nodoc


class RecoveringIdle implements Recovering {
  const RecoveringIdle();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveringIdle);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Recovering.idle()';
}


}




/// @nodoc


class RecoveringWorking implements Recovering {
  const RecoveringWorking();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveringWorking);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Recovering.working()';
}


}




/// @nodoc


class RecoveringWrong implements Recovering {
  const RecoveringWrong(this.problem, {this.detail});
  

 final  String problem;
 final  String? detail;

/// Create a copy of Recovering
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RecoveringWrongCopyWith<RecoveringWrong> get copyWith => _$RecoveringWrongCopyWithImpl<RecoveringWrong>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveringWrong&&(identical(other.problem, problem) || other.problem == problem)&&(identical(other.detail, detail) || other.detail == detail));
}


@override
int get hashCode {
    return Object.hash(runtimeType,problem,detail);
}

@override
String toString() {
    return 'Recovering.wrong(problem: $problem, detail: $detail)';
}


}

/// @nodoc
abstract mixin class $RecoveringWrongCopyWith<$Res> implements $RecoveringCopyWith<$Res> {
  factory $RecoveringWrongCopyWith(RecoveringWrong value, $Res Function(RecoveringWrong) _then) = _$RecoveringWrongCopyWithImpl;
@useResult
$Res call({
 String problem, String? detail
});




}
/// @nodoc
class _$RecoveringWrongCopyWithImpl<$Res>
    implements $RecoveringWrongCopyWith<$Res> {
  _$RecoveringWrongCopyWithImpl(this._self, this._then);

  final RecoveringWrong _self;
  final $Res Function(RecoveringWrong) _then;

/// Create a copy of Recovering
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? problem = null,Object? detail = freezed,}) {
  return _then(RecoveringWrong(
null == problem ? _self.problem : problem // ignore: cast_nullable_to_non_nullable
as String,detail: freezed == detail ? _self.detail : detail // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class RecoveringDone implements Recovering {
  const RecoveringDone();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveringDone);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Recovering.done()';
}


}




// dart format on
