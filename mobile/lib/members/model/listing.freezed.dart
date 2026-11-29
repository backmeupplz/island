// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'listing.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Inviting {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is Inviting);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Inviting()';
}


}

/// @nodoc
class $InvitingCopyWith<$Res>  {
$InvitingCopyWith(Inviting _, $Res Function(Inviting) __);
}


/// Adds pattern-matching-related methods to [Inviting].
extension InvitingPatterns on Inviting {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( InvitingIdle value)?  idle,TResult Function( InvitingWorking value)?  working,TResult Function( InvitingOpen value)?  open,TResult Function( InvitingFailed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case InvitingIdle() when idle != null:
return idle(_that);case InvitingWorking() when working != null:
return working(_that);case InvitingOpen() when open != null:
return open(_that);case InvitingFailed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( InvitingIdle value)  idle,required TResult Function( InvitingWorking value)  working,required TResult Function( InvitingOpen value)  open,required TResult Function( InvitingFailed value)  failed,}){
final _that = this;
switch (_that) {
case InvitingIdle():
return idle(_that);case InvitingWorking():
return working(_that);case InvitingOpen():
return open(_that);case InvitingFailed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( InvitingIdle value)?  idle,TResult? Function( InvitingWorking value)?  working,TResult? Function( InvitingOpen value)?  open,TResult? Function( InvitingFailed value)?  failed,}){
final _that = this;
switch (_that) {
case InvitingIdle() when idle != null:
return idle(_that);case InvitingWorking() when working != null:
return working(_that);case InvitingOpen() when open != null:
return open(_that);case InvitingFailed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  idle,TResult Function( String? slot)?  working,TResult Function( InviteResponse invitation,  String? slot)?  open,TResult Function( String detail,  String? slot)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case InvitingIdle() when idle != null:
return idle();case InvitingWorking() when working != null:
return working(_that.slot);case InvitingOpen() when open != null:
return open(_that.invitation,_that.slot);case InvitingFailed() when failed != null:
return failed(_that.detail,_that.slot);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  idle,required TResult Function( String? slot)  working,required TResult Function( InviteResponse invitation,  String? slot)  open,required TResult Function( String detail,  String? slot)  failed,}) {final _that = this;
switch (_that) {
case InvitingIdle():
return idle();case InvitingWorking():
return working(_that.slot);case InvitingOpen():
return open(_that.invitation,_that.slot);case InvitingFailed():
return failed(_that.detail,_that.slot);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  idle,TResult? Function( String? slot)?  working,TResult? Function( InviteResponse invitation,  String? slot)?  open,TResult? Function( String detail,  String? slot)?  failed,}) {final _that = this;
switch (_that) {
case InvitingIdle() when idle != null:
return idle();case InvitingWorking() when working != null:
return working(_that.slot);case InvitingOpen() when open != null:
return open(_that.invitation,_that.slot);case InvitingFailed() when failed != null:
return failed(_that.detail,_that.slot);case _:
  return null;

}
}

}

/// @nodoc


class InvitingIdle implements Inviting {
  const InvitingIdle();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InvitingIdle);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Inviting.idle()';
}


}




/// @nodoc


class InvitingWorking implements Inviting {
  const InvitingWorking({this.slot});
  

 final  String? slot;

/// Create a copy of Inviting
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$InvitingWorkingCopyWith<InvitingWorking> get copyWith => _$InvitingWorkingCopyWithImpl<InvitingWorking>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InvitingWorking&&(identical(other.slot, slot) || other.slot == slot));
}


@override
int get hashCode {
    return Object.hash(runtimeType,slot);
}

@override
String toString() {
    return 'Inviting.working(slot: $slot)';
}


}

/// @nodoc
abstract mixin class $InvitingWorkingCopyWith<$Res> implements $InvitingCopyWith<$Res> {
  factory $InvitingWorkingCopyWith(InvitingWorking value, $Res Function(InvitingWorking) _then) = _$InvitingWorkingCopyWithImpl;
@useResult
$Res call({
 String? slot
});




}
/// @nodoc
class _$InvitingWorkingCopyWithImpl<$Res>
    implements $InvitingWorkingCopyWith<$Res> {
  _$InvitingWorkingCopyWithImpl(this._self, this._then);

  final InvitingWorking _self;
  final $Res Function(InvitingWorking) _then;

/// Create a copy of Inviting
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? slot = freezed,}) {
  return _then(InvitingWorking(
slot: freezed == slot ? _self.slot : slot // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class InvitingOpen implements Inviting {
  const InvitingOpen(this.invitation, {this.slot});
  

 final  InviteResponse invitation;
 final  String? slot;

/// Create a copy of Inviting
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$InvitingOpenCopyWith<InvitingOpen> get copyWith => _$InvitingOpenCopyWithImpl<InvitingOpen>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InvitingOpen&&(identical(other.invitation, invitation) || other.invitation == invitation)&&(identical(other.slot, slot) || other.slot == slot));
}


@override
int get hashCode {
    return Object.hash(runtimeType,invitation,slot);
}

@override
String toString() {
    return 'Inviting.open(invitation: $invitation, slot: $slot)';
}


}

/// @nodoc
abstract mixin class $InvitingOpenCopyWith<$Res> implements $InvitingCopyWith<$Res> {
  factory $InvitingOpenCopyWith(InvitingOpen value, $Res Function(InvitingOpen) _then) = _$InvitingOpenCopyWithImpl;
@useResult
$Res call({
 InviteResponse invitation, String? slot
});




}
/// @nodoc
class _$InvitingOpenCopyWithImpl<$Res>
    implements $InvitingOpenCopyWith<$Res> {
  _$InvitingOpenCopyWithImpl(this._self, this._then);

  final InvitingOpen _self;
  final $Res Function(InvitingOpen) _then;

/// Create a copy of Inviting
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? invitation = null,Object? slot = freezed,}) {
  return _then(InvitingOpen(
null == invitation ? _self.invitation : invitation // ignore: cast_nullable_to_non_nullable
as InviteResponse,slot: freezed == slot ? _self.slot : slot // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class InvitingFailed implements Inviting {
  const InvitingFailed(this.detail, {this.slot});
  

 final  String detail;
 final  String? slot;

/// Create a copy of Inviting
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$InvitingFailedCopyWith<InvitingFailed> get copyWith => _$InvitingFailedCopyWithImpl<InvitingFailed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InvitingFailed&&(identical(other.detail, detail) || other.detail == detail)&&(identical(other.slot, slot) || other.slot == slot));
}


@override
int get hashCode {
    return Object.hash(runtimeType,detail,slot);
}

@override
String toString() {
    return 'Inviting.failed(detail: $detail, slot: $slot)';
}


}

/// @nodoc
abstract mixin class $InvitingFailedCopyWith<$Res> implements $InvitingCopyWith<$Res> {
  factory $InvitingFailedCopyWith(InvitingFailed value, $Res Function(InvitingFailed) _then) = _$InvitingFailedCopyWithImpl;
@useResult
$Res call({
 String detail, String? slot
});




}
/// @nodoc
class _$InvitingFailedCopyWithImpl<$Res>
    implements $InvitingFailedCopyWith<$Res> {
  _$InvitingFailedCopyWithImpl(this._self, this._then);

  final InvitingFailed _self;
  final $Res Function(InvitingFailed) _then;

/// Create a copy of Inviting
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? detail = null,Object? slot = freezed,}) {
  return _then(InvitingFailed(
null == detail ? _self.detail : detail // ignore: cast_nullable_to_non_nullable
as String,slot: freezed == slot ? _self.slot : slot // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc
mixin _$NetworkOffer {

 Deployment get network; bool get fromBuild;
/// Create a copy of NetworkOffer
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$NetworkOfferCopyWith<NetworkOffer> get copyWith => _$NetworkOfferCopyWithImpl<NetworkOffer>(this as NetworkOffer, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as NetworkOffer;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is NetworkOffer&&(identical(other.network, _this.network) || other.network == _this.network)&&(identical(other.fromBuild, _this.fromBuild) || other.fromBuild == _this.fromBuild));
}


@override
int get hashCode {
  final _this = this as NetworkOffer;
  return Object.hash(runtimeType,_this.network,_this.fromBuild);
}

@override
String toString() {
  final _this = this as NetworkOffer;
  return 'NetworkOffer(network: ${_this.network}, fromBuild: ${_this.fromBuild})';
}


}

/// @nodoc
abstract mixin class $NetworkOfferCopyWith<$Res>  {
  factory $NetworkOfferCopyWith(NetworkOffer value, $Res Function(NetworkOffer) _then) = _$NetworkOfferCopyWithImpl;
@useResult
$Res call({
 Deployment network, bool fromBuild
});


$DeploymentCopyWith<$Res> get network;

}
/// @nodoc
class _$NetworkOfferCopyWithImpl<$Res>
    implements $NetworkOfferCopyWith<$Res> {
  _$NetworkOfferCopyWithImpl(this._self, this._then);

  final NetworkOffer _self;
  final $Res Function(NetworkOffer) _then;

/// Create a copy of NetworkOffer
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? network = null,Object? fromBuild = null,}) {
  return _then(NetworkOffer(
network: null == network ? _self.network : network // ignore: cast_nullable_to_non_nullable
as Deployment,fromBuild: null == fromBuild ? _self.fromBuild : fromBuild // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}
/// Create a copy of NetworkOffer
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DeploymentCopyWith<$Res> get network {
  
  return $DeploymentCopyWith<$Res>(_self.network, (value) {
    return _then(_self.copyWith(network: value));
  });
}
}


/// Adds pattern-matching-related methods to [NetworkOffer].
extension NetworkOfferPatterns on NetworkOffer {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _NetworkOffer value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _NetworkOffer() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _NetworkOffer value)  $default,){
final _that = this;
switch (_that) {
case _NetworkOffer():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _NetworkOffer value)?  $default,){
final _that = this;
switch (_that) {
case _NetworkOffer() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( Deployment network,  bool fromBuild)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _NetworkOffer() when $default != null:
return $default(_that.network,_that.fromBuild);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( Deployment network,  bool fromBuild)  $default,) {final _that = this;
switch (_that) {
case _NetworkOffer():
return $default(_that.network,_that.fromBuild);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( Deployment network,  bool fromBuild)?  $default,) {final _that = this;
switch (_that) {
case _NetworkOffer() when $default != null:
return $default(_that.network,_that.fromBuild);case _:
  return null;

}
}

}

/// @nodoc


class _NetworkOffer implements NetworkOffer {
  const _NetworkOffer({required this.network, required this.fromBuild});
  

@override final  Deployment network;
@override final  bool fromBuild;

/// Create a copy of NetworkOffer
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$NetworkOfferCopyWith<_NetworkOffer> get copyWith => __$NetworkOfferCopyWithImpl<_NetworkOffer>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _NetworkOffer&&(identical(other.network, network) || other.network == network)&&(identical(other.fromBuild, fromBuild) || other.fromBuild == fromBuild));
}


@override
int get hashCode {
    return Object.hash(runtimeType,network,fromBuild);
}

@override
String toString() {
    return 'NetworkOffer(network: $network, fromBuild: $fromBuild)';
}


}

/// @nodoc
abstract mixin class _$NetworkOfferCopyWith<$Res> implements $NetworkOfferCopyWith<$Res> {
  factory _$NetworkOfferCopyWith(_NetworkOffer value, $Res Function(_NetworkOffer) _then) = __$NetworkOfferCopyWithImpl;
@override @useResult
$Res call({
 Deployment network, bool fromBuild
});


@override $DeploymentCopyWith<$Res> get network;

}
/// @nodoc
class __$NetworkOfferCopyWithImpl<$Res>
    implements _$NetworkOfferCopyWith<$Res> {
  __$NetworkOfferCopyWithImpl(this._self, this._then);

  final _NetworkOffer _self;
  final $Res Function(_NetworkOffer) _then;

/// Create a copy of NetworkOffer
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? network = null,Object? fromBuild = null,}) {
  return _then(_NetworkOffer(
network: null == network ? _self.network : network // ignore: cast_nullable_to_non_nullable
as Deployment,fromBuild: null == fromBuild ? _self.fromBuild : fromBuild // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

/// Create a copy of NetworkOffer
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DeploymentCopyWith<$Res> get network {
  
  return $DeploymentCopyWith<$Res>(_self.network, (value) {
    return _then(_self.copyWith(network: value));
  });
}
}

/// @nodoc
mixin _$Listing {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is Listing);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Listing()';
}


}

/// @nodoc
class $ListingCopyWith<$Res>  {
$ListingCopyWith(Listing _, $Res Function(Listing) __);
}


/// Adds pattern-matching-related methods to [Listing].
extension ListingPatterns on Listing {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( ListingLoading value)?  loading,TResult Function( ListingListed value)?  listed,TResult Function( ListingFailed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case ListingLoading() when loading != null:
return loading(_that);case ListingListed() when listed != null:
return listed(_that);case ListingFailed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( ListingLoading value)  loading,required TResult Function( ListingListed value)  listed,required TResult Function( ListingFailed value)  failed,}){
final _that = this;
switch (_that) {
case ListingLoading():
return loading(_that);case ListingListed():
return listed(_that);case ListingFailed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( ListingLoading value)?  loading,TResult? Function( ListingListed value)?  listed,TResult? Function( ListingFailed value)?  failed,}){
final _that = this;
switch (_that) {
case ListingLoading() when loading != null:
return loading(_that);case ListingListed() when listed != null:
return listed(_that);case ListingFailed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  loading,TResult Function( IList<Member> members,  IList<LockKey> offered,  IList<NetworkOffer> networks,  IList<LimitedSlot> slots,  SignedRoster? proposal,  String? problem,  String? detail,  String? working)?  listed,TResult Function( String detail)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case ListingLoading() when loading != null:
return loading();case ListingListed() when listed != null:
return listed(_that.members,_that.offered,_that.networks,_that.slots,_that.proposal,_that.problem,_that.detail,_that.working);case ListingFailed() when failed != null:
return failed(_that.detail);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  loading,required TResult Function( IList<Member> members,  IList<LockKey> offered,  IList<NetworkOffer> networks,  IList<LimitedSlot> slots,  SignedRoster? proposal,  String? problem,  String? detail,  String? working)  listed,required TResult Function( String detail)  failed,}) {final _that = this;
switch (_that) {
case ListingLoading():
return loading();case ListingListed():
return listed(_that.members,_that.offered,_that.networks,_that.slots,_that.proposal,_that.problem,_that.detail,_that.working);case ListingFailed():
return failed(_that.detail);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  loading,TResult? Function( IList<Member> members,  IList<LockKey> offered,  IList<NetworkOffer> networks,  IList<LimitedSlot> slots,  SignedRoster? proposal,  String? problem,  String? detail,  String? working)?  listed,TResult? Function( String detail)?  failed,}) {final _that = this;
switch (_that) {
case ListingLoading() when loading != null:
return loading();case ListingListed() when listed != null:
return listed(_that.members,_that.offered,_that.networks,_that.slots,_that.proposal,_that.problem,_that.detail,_that.working);case ListingFailed() when failed != null:
return failed(_that.detail);case _:
  return null;

}
}

}

/// @nodoc


class ListingLoading implements Listing {
  const ListingLoading();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ListingLoading);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'Listing.loading()';
}


}




/// @nodoc


class ListingListed implements Listing {
  const ListingListed({required this.members, required this.offered, this.networks = const IListConst<NetworkOffer>([]), this.slots = const IListConst<LimitedSlot>([]), this.proposal, this.problem, this.detail, this.working});
  

 final  IList<Member> members;
 final  IList<LockKey> offered;
@JsonKey() final  IList<NetworkOffer> networks;
@JsonKey() final  IList<LimitedSlot> slots;
 final  SignedRoster? proposal;
 final  String? problem;
 final  String? detail;
 final  String? working;

/// Create a copy of Listing
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ListingListedCopyWith<ListingListed> get copyWith => _$ListingListedCopyWithImpl<ListingListed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ListingListed&&const DeepCollectionEquality().equals(other.members, members)&&const DeepCollectionEquality().equals(other.offered, offered)&&const DeepCollectionEquality().equals(other.networks, networks)&&const DeepCollectionEquality().equals(other.slots, slots)&&(identical(other.proposal, proposal) || other.proposal == proposal)&&(identical(other.problem, problem) || other.problem == problem)&&(identical(other.detail, detail) || other.detail == detail)&&(identical(other.working, working) || other.working == working));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(members),const DeepCollectionEquality().hash(offered),const DeepCollectionEquality().hash(networks),const DeepCollectionEquality().hash(slots),proposal,problem,detail,working);
}

@override
String toString() {
    return 'Listing.listed(members: $members, offered: $offered, networks: $networks, slots: $slots, proposal: $proposal, problem: $problem, detail: $detail, working: $working)';
}


}

/// @nodoc
abstract mixin class $ListingListedCopyWith<$Res> implements $ListingCopyWith<$Res> {
  factory $ListingListedCopyWith(ListingListed value, $Res Function(ListingListed) _then) = _$ListingListedCopyWithImpl;
@useResult
$Res call({
 IList<Member> members, IList<LockKey> offered, IList<NetworkOffer> networks, IList<LimitedSlot> slots, SignedRoster? proposal, String? problem, String? detail, String? working
});




}
/// @nodoc
class _$ListingListedCopyWithImpl<$Res>
    implements $ListingListedCopyWith<$Res> {
  _$ListingListedCopyWithImpl(this._self, this._then);

  final ListingListed _self;
  final $Res Function(ListingListed) _then;

/// Create a copy of Listing
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? members = null,Object? offered = null,Object? networks = null,Object? slots = null,Object? proposal = freezed,Object? problem = freezed,Object? detail = freezed,Object? working = freezed,}) {
  return _then(ListingListed(
members: null == members ? _self.members : members // ignore: cast_nullable_to_non_nullable
as IList<Member>,offered: null == offered ? _self.offered : offered // ignore: cast_nullable_to_non_nullable
as IList<LockKey>,networks: null == networks ? _self.networks : networks // ignore: cast_nullable_to_non_nullable
as IList<NetworkOffer>,slots: null == slots ? _self.slots : slots // ignore: cast_nullable_to_non_nullable
as IList<LimitedSlot>,proposal: freezed == proposal ? _self.proposal : proposal // ignore: cast_nullable_to_non_nullable
as SignedRoster?,problem: freezed == problem ? _self.problem : problem // ignore: cast_nullable_to_non_nullable
as String?,detail: freezed == detail ? _self.detail : detail // ignore: cast_nullable_to_non_nullable
as String?,working: freezed == working ? _self.working : working // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class ListingFailed implements Listing {
  const ListingFailed(this.detail);
  

 final  String detail;

/// Create a copy of Listing
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ListingFailedCopyWith<ListingFailed> get copyWith => _$ListingFailedCopyWithImpl<ListingFailed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ListingFailed&&(identical(other.detail, detail) || other.detail == detail));
}


@override
int get hashCode {
    return Object.hash(runtimeType,detail);
}

@override
String toString() {
    return 'Listing.failed(detail: $detail)';
}


}

/// @nodoc
abstract mixin class $ListingFailedCopyWith<$Res> implements $ListingCopyWith<$Res> {
  factory $ListingFailedCopyWith(ListingFailed value, $Res Function(ListingFailed) _then) = _$ListingFailedCopyWithImpl;
@useResult
$Res call({
 String detail
});




}
/// @nodoc
class _$ListingFailedCopyWithImpl<$Res>
    implements $ListingFailedCopyWith<$Res> {
  _$ListingFailedCopyWithImpl(this._self, this._then);

  final ListingFailed _self;
  final $Res Function(ListingFailed) _then;

/// Create a copy of Listing
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? detail = null,}) {
  return _then(ListingFailed(
null == detail ? _self.detail : detail // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
