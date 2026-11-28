// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'held.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Held {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is Held);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Held()';
}


}

/// @nodoc
class $HeldCopyWith<$Res>  {
$HeldCopyWith(Held _, $Res Function(Held) __);
}


/// Adds pattern-matching-related methods to [Held].
extension HeldPatterns on Held {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( HeldUnread value)?  unread,TResult Function( HeldNone value)?  none,TResult Function( HeldMember value)?  member,required TResult orElse(),}){
final _that = this;
switch (_that) {
case HeldUnread() when unread != null:
return unread(_that);case HeldNone() when none != null:
return none(_that);case HeldMember() when member != null:
return member(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( HeldUnread value)  unread,required TResult Function( HeldNone value)  none,required TResult Function( HeldMember value)  member,}){
final _that = this;
switch (_that) {
case HeldUnread():
return unread(_that);case HeldNone():
return none(_that);case HeldMember():
return member(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( HeldUnread value)?  unread,TResult? Function( HeldNone value)?  none,TResult? Function( HeldMember value)?  member,}){
final _that = this;
switch (_that) {
case HeldUnread() when unread != null:
return unread(_that);case HeldNone() when none != null:
return none(_that);case HeldMember() when member != null:
return member(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  unread,TResult Function()?  none,TResult Function( String privateKey,  Membership membership,  String edgeBase)?  member,required TResult orElse(),}) {final _that = this;
switch (_that) {
case HeldUnread() when unread != null:
return unread();case HeldNone() when none != null:
return none();case HeldMember() when member != null:
return member(_that.privateKey,_that.membership,_that.edgeBase);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  unread,required TResult Function()  none,required TResult Function( String privateKey,  Membership membership,  String edgeBase)  member,}) {final _that = this;
switch (_that) {
case HeldUnread():
return unread();case HeldNone():
return none();case HeldMember():
return member(_that.privateKey,_that.membership,_that.edgeBase);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  unread,TResult? Function()?  none,TResult? Function( String privateKey,  Membership membership,  String edgeBase)?  member,}) {final _that = this;
switch (_that) {
case HeldUnread() when unread != null:
return unread();case HeldNone() when none != null:
return none();case HeldMember() when member != null:
return member(_that.privateKey,_that.membership,_that.edgeBase);case _:
  return null;

}
}

}

/// @nodoc


class HeldUnread implements Held {
  const HeldUnread();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HeldUnread);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Held.unread()';
}


}




/// @nodoc


class HeldNone implements Held {
  const HeldNone();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HeldNone);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Held.none()';
}


}




/// @nodoc


class HeldMember implements Held {
  const HeldMember({required this.privateKey, required this.membership, required this.edgeBase});
  

 final  String privateKey;
 final  Membership membership;
 final  String edgeBase;

/// Create a copy of Held
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HeldMemberCopyWith<HeldMember> get copyWith => _$HeldMemberCopyWithImpl<HeldMember>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HeldMember&&(identical(other.privateKey, privateKey) || other.privateKey == privateKey)&&(identical(other.membership, membership) || other.membership == membership)&&(identical(other.edgeBase, edgeBase) || other.edgeBase == edgeBase));
}


@override
int get hashCode {
    return Object.hash(runtimeType,privateKey,membership,edgeBase);
}

@override
String toString() {
    return 'Held.member(privateKey: $privateKey, membership: $membership, edgeBase: $edgeBase)';
}


}

/// @nodoc
abstract mixin class $HeldMemberCopyWith<$Res> implements $HeldCopyWith<$Res> {
  factory $HeldMemberCopyWith(HeldMember value, $Res Function(HeldMember) _then) = _$HeldMemberCopyWithImpl;
@useResult
$Res call({
 String privateKey, Membership membership, String edgeBase
});




}
/// @nodoc
class _$HeldMemberCopyWithImpl<$Res>
    implements $HeldMemberCopyWith<$Res> {
  _$HeldMemberCopyWithImpl(this._self, this._then);

  final HeldMember _self;
  final $Res Function(HeldMember) _then;

/// Create a copy of Held
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? privateKey = null,Object? membership = null,Object? edgeBase = null,}) {
  return _then(HeldMember(
privateKey: null == privateKey ? _self.privateKey : privateKey // ignore: cast_nullable_to_non_nullable
as String,membership: null == membership ? _self.membership : membership // ignore: cast_nullable_to_non_nullable
as Membership,edgeBase: null == edgeBase ? _self.edgeBase : edgeBase // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
