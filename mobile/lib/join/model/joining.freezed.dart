// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'joining.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$JoinForm {

 Invitation get invitation; String get name;
/// Create a copy of JoinForm
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$JoinFormCopyWith<JoinForm> get copyWith => _$JoinFormCopyWithImpl<JoinForm>(this as JoinForm, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as JoinForm;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is JoinForm&&(identical(other.invitation, _this.invitation) || other.invitation == _this.invitation)&&(identical(other.name, _this.name) || other.name == _this.name));
}


@override
int get hashCode {
  final _this = this as JoinForm;
  return Object.hash(runtimeType,_this.invitation,_this.name);
}

@override
String toString() {
  final _this = this as JoinForm;
  return 'JoinForm(invitation: ${_this.invitation}, name: ${_this.name})';
}


}

/// @nodoc
abstract mixin class $JoinFormCopyWith<$Res>  {
  factory $JoinFormCopyWith(JoinForm value, $Res Function(JoinForm) _then) = _$JoinFormCopyWithImpl;
@useResult
$Res call({
 Invitation invitation, String name
});


$InvitationCopyWith<$Res> get invitation;

}
/// @nodoc
class _$JoinFormCopyWithImpl<$Res>
    implements $JoinFormCopyWith<$Res> {
  _$JoinFormCopyWithImpl(this._self, this._then);

  final JoinForm _self;
  final $Res Function(JoinForm) _then;

/// Create a copy of JoinForm
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? invitation = null,Object? name = null,}) {
  return _then(JoinForm(
invitation: null == invitation ? _self.invitation : invitation // ignore: cast_nullable_to_non_nullable
as Invitation,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,
  ));
}
/// Create a copy of JoinForm
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$InvitationCopyWith<$Res> get invitation {
  
  return $InvitationCopyWith<$Res>(_self.invitation, (value) {
    return _then(_self.copyWith(invitation: value));
  });
}
}


/// Adds pattern-matching-related methods to [JoinForm].
extension JoinFormPatterns on JoinForm {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _JoinForm value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _JoinForm() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _JoinForm value)  $default,){
final _that = this;
switch (_that) {
case _JoinForm():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _JoinForm value)?  $default,){
final _that = this;
switch (_that) {
case _JoinForm() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( Invitation invitation,  String name)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _JoinForm() when $default != null:
return $default(_that.invitation,_that.name);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( Invitation invitation,  String name)  $default,) {final _that = this;
switch (_that) {
case _JoinForm():
return $default(_that.invitation,_that.name);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( Invitation invitation,  String name)?  $default,) {final _that = this;
switch (_that) {
case _JoinForm() when $default != null:
return $default(_that.invitation,_that.name);case _:
  return null;

}
}

}

/// @nodoc


class _JoinForm implements JoinForm {
  const _JoinForm({required this.invitation, required this.name});
  

@override final  Invitation invitation;
@override final  String name;

/// Create a copy of JoinForm
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$JoinFormCopyWith<_JoinForm> get copyWith => __$JoinFormCopyWithImpl<_JoinForm>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _JoinForm&&(identical(other.invitation, invitation) || other.invitation == invitation)&&(identical(other.name, name) || other.name == name));
}


@override
int get hashCode {
    return Object.hash(runtimeType,invitation,name);
}

@override
String toString() {
    return 'JoinForm(invitation: $invitation, name: $name)';
}


}

/// @nodoc
abstract mixin class _$JoinFormCopyWith<$Res> implements $JoinFormCopyWith<$Res> {
  factory _$JoinFormCopyWith(_JoinForm value, $Res Function(_JoinForm) _then) = __$JoinFormCopyWithImpl;
@override @useResult
$Res call({
 Invitation invitation, String name
});


@override $InvitationCopyWith<$Res> get invitation;

}
/// @nodoc
class __$JoinFormCopyWithImpl<$Res>
    implements _$JoinFormCopyWith<$Res> {
  __$JoinFormCopyWithImpl(this._self, this._then);

  final _JoinForm _self;
  final $Res Function(_JoinForm) _then;

/// Create a copy of JoinForm
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? invitation = null,Object? name = null,}) {
  return _then(_JoinForm(
invitation: null == invitation ? _self.invitation : invitation // ignore: cast_nullable_to_non_nullable
as Invitation,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

/// Create a copy of JoinForm
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$InvitationCopyWith<$Res> get invitation {
  
  return $InvitationCopyWith<$Res>(_self.invitation, (value) {
    return _then(_self.copyWith(invitation: value));
  });
}
}

/// @nodoc
mixin _$Joining {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is Joining);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Joining()';
}


}

/// @nodoc
class $JoiningCopyWith<$Res>  {
$JoiningCopyWith(Joining _, $Res Function(Joining) __);
}


/// Adds pattern-matching-related methods to [Joining].
extension JoiningPatterns on Joining {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( JoiningIdle value)?  idle,TResult Function( JoiningWorking value)?  working,TResult Function( JoiningFailed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case JoiningIdle() when idle != null:
return idle(_that);case JoiningWorking() when working != null:
return working(_that);case JoiningFailed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( JoiningIdle value)  idle,required TResult Function( JoiningWorking value)  working,required TResult Function( JoiningFailed value)  failed,}){
final _that = this;
switch (_that) {
case JoiningIdle():
return idle(_that);case JoiningWorking():
return working(_that);case JoiningFailed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( JoiningIdle value)?  idle,TResult? Function( JoiningWorking value)?  working,TResult? Function( JoiningFailed value)?  failed,}){
final _that = this;
switch (_that) {
case JoiningIdle() when idle != null:
return idle(_that);case JoiningWorking() when working != null:
return working(_that);case JoiningFailed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  idle,TResult Function()?  working,TResult Function( String problem,  String? detail)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case JoiningIdle() when idle != null:
return idle();case JoiningWorking() when working != null:
return working();case JoiningFailed() when failed != null:
return failed(_that.problem,_that.detail);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  idle,required TResult Function()  working,required TResult Function( String problem,  String? detail)  failed,}) {final _that = this;
switch (_that) {
case JoiningIdle():
return idle();case JoiningWorking():
return working();case JoiningFailed():
return failed(_that.problem,_that.detail);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  idle,TResult? Function()?  working,TResult? Function( String problem,  String? detail)?  failed,}) {final _that = this;
switch (_that) {
case JoiningIdle() when idle != null:
return idle();case JoiningWorking() when working != null:
return working();case JoiningFailed() when failed != null:
return failed(_that.problem,_that.detail);case _:
  return null;

}
}

}

/// @nodoc


class JoiningIdle implements Joining {
  const JoiningIdle();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is JoiningIdle);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Joining.idle()';
}


}




/// @nodoc


class JoiningWorking implements Joining {
  const JoiningWorking();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is JoiningWorking);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Joining.working()';
}


}




/// @nodoc


class JoiningFailed implements Joining {
  const JoiningFailed(this.problem, {this.detail});
  

 final  String problem;
 final  String? detail;

/// Create a copy of Joining
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$JoiningFailedCopyWith<JoiningFailed> get copyWith => _$JoiningFailedCopyWithImpl<JoiningFailed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is JoiningFailed&&(identical(other.problem, problem) || other.problem == problem)&&(identical(other.detail, detail) || other.detail == detail));
}


@override
int get hashCode {
    return Object.hash(runtimeType,problem,detail);
}

@override
String toString() {
    return 'Joining.failed(problem: $problem, detail: $detail)';
}


}

/// @nodoc
abstract mixin class $JoiningFailedCopyWith<$Res> implements $JoiningCopyWith<$Res> {
  factory $JoiningFailedCopyWith(JoiningFailed value, $Res Function(JoiningFailed) _then) = _$JoiningFailedCopyWithImpl;
@useResult
$Res call({
 String problem, String? detail
});




}
/// @nodoc
class _$JoiningFailedCopyWithImpl<$Res>
    implements $JoiningFailedCopyWith<$Res> {
  _$JoiningFailedCopyWithImpl(this._self, this._then);

  final JoiningFailed _self;
  final $Res Function(JoiningFailed) _then;

/// Create a copy of Joining
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? problem = null,Object? detail = freezed,}) {
  return _then(JoiningFailed(
null == problem ? _self.problem : problem // ignore: cast_nullable_to_non_nullable
as String,detail: freezed == detail ? _self.detail : detail // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
