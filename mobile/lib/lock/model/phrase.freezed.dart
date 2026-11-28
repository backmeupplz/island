// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'phrase.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PhraseRead {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PhraseRead);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'PhraseRead()';
}


}

/// @nodoc
class $PhraseReadCopyWith<$Res>  {
$PhraseReadCopyWith(PhraseRead _, $Res Function(PhraseRead) __);
}


/// Adds pattern-matching-related methods to [PhraseRead].
extension PhraseReadPatterns on PhraseRead {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( PhraseEntropy value)?  entropy,TResult Function( PhraseCount value)?  count,TResult Function( PhraseUnknown value)?  unknown,TResult Function( PhraseChecksum value)?  checksum,required TResult orElse(),}){
final _that = this;
switch (_that) {
case PhraseEntropy() when entropy != null:
return entropy(_that);case PhraseCount() when count != null:
return count(_that);case PhraseUnknown() when unknown != null:
return unknown(_that);case PhraseChecksum() when checksum != null:
return checksum(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( PhraseEntropy value)  entropy,required TResult Function( PhraseCount value)  count,required TResult Function( PhraseUnknown value)  unknown,required TResult Function( PhraseChecksum value)  checksum,}){
final _that = this;
switch (_that) {
case PhraseEntropy():
return entropy(_that);case PhraseCount():
return count(_that);case PhraseUnknown():
return unknown(_that);case PhraseChecksum():
return checksum(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( PhraseEntropy value)?  entropy,TResult? Function( PhraseCount value)?  count,TResult? Function( PhraseUnknown value)?  unknown,TResult? Function( PhraseChecksum value)?  checksum,}){
final _that = this;
switch (_that) {
case PhraseEntropy() when entropy != null:
return entropy(_that);case PhraseCount() when count != null:
return count(_that);case PhraseUnknown() when unknown != null:
return unknown(_that);case PhraseChecksum() when checksum != null:
return checksum(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( Uint8List entropy)?  entropy,TResult Function( int words)?  count,TResult Function( String word)?  unknown,TResult Function()?  checksum,required TResult orElse(),}) {final _that = this;
switch (_that) {
case PhraseEntropy() when entropy != null:
return entropy(_that.entropy);case PhraseCount() when count != null:
return count(_that.words);case PhraseUnknown() when unknown != null:
return unknown(_that.word);case PhraseChecksum() when checksum != null:
return checksum();case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( Uint8List entropy)  entropy,required TResult Function( int words)  count,required TResult Function( String word)  unknown,required TResult Function()  checksum,}) {final _that = this;
switch (_that) {
case PhraseEntropy():
return entropy(_that.entropy);case PhraseCount():
return count(_that.words);case PhraseUnknown():
return unknown(_that.word);case PhraseChecksum():
return checksum();}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( Uint8List entropy)?  entropy,TResult? Function( int words)?  count,TResult? Function( String word)?  unknown,TResult? Function()?  checksum,}) {final _that = this;
switch (_that) {
case PhraseEntropy() when entropy != null:
return entropy(_that.entropy);case PhraseCount() when count != null:
return count(_that.words);case PhraseUnknown() when unknown != null:
return unknown(_that.word);case PhraseChecksum() when checksum != null:
return checksum();case _:
  return null;

}
}

}

/// @nodoc


class PhraseEntropy implements PhraseRead {
  const PhraseEntropy(this.entropy);
  

 final  Uint8List entropy;

/// Create a copy of PhraseRead
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PhraseEntropyCopyWith<PhraseEntropy> get copyWith => _$PhraseEntropyCopyWithImpl<PhraseEntropy>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PhraseEntropy&&const DeepCollectionEquality().equals(other.entropy, entropy));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(entropy));
}

@override
String toString() {
    return 'PhraseRead.entropy(entropy: $entropy)';
}


}

/// @nodoc
abstract mixin class $PhraseEntropyCopyWith<$Res> implements $PhraseReadCopyWith<$Res> {
  factory $PhraseEntropyCopyWith(PhraseEntropy value, $Res Function(PhraseEntropy) _then) = _$PhraseEntropyCopyWithImpl;
@useResult
$Res call({
 Uint8List entropy
});




}
/// @nodoc
class _$PhraseEntropyCopyWithImpl<$Res>
    implements $PhraseEntropyCopyWith<$Res> {
  _$PhraseEntropyCopyWithImpl(this._self, this._then);

  final PhraseEntropy _self;
  final $Res Function(PhraseEntropy) _then;

/// Create a copy of PhraseRead
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? entropy = null,}) {
  return _then(PhraseEntropy(
null == entropy ? _self.entropy : entropy // ignore: cast_nullable_to_non_nullable
as Uint8List,
  ));
}


}

/// @nodoc


class PhraseCount implements PhraseRead {
  const PhraseCount(this.words);
  

 final  int words;

/// Create a copy of PhraseRead
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PhraseCountCopyWith<PhraseCount> get copyWith => _$PhraseCountCopyWithImpl<PhraseCount>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PhraseCount&&(identical(other.words, words) || other.words == words));
}


@override
int get hashCode {
    return Object.hash(runtimeType,words);
}

@override
String toString() {
    return 'PhraseRead.count(words: $words)';
}


}

/// @nodoc
abstract mixin class $PhraseCountCopyWith<$Res> implements $PhraseReadCopyWith<$Res> {
  factory $PhraseCountCopyWith(PhraseCount value, $Res Function(PhraseCount) _then) = _$PhraseCountCopyWithImpl;
@useResult
$Res call({
 int words
});




}
/// @nodoc
class _$PhraseCountCopyWithImpl<$Res>
    implements $PhraseCountCopyWith<$Res> {
  _$PhraseCountCopyWithImpl(this._self, this._then);

  final PhraseCount _self;
  final $Res Function(PhraseCount) _then;

/// Create a copy of PhraseRead
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? words = null,}) {
  return _then(PhraseCount(
null == words ? _self.words : words // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class PhraseUnknown implements PhraseRead {
  const PhraseUnknown(this.word);
  

 final  String word;

/// Create a copy of PhraseRead
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PhraseUnknownCopyWith<PhraseUnknown> get copyWith => _$PhraseUnknownCopyWithImpl<PhraseUnknown>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PhraseUnknown&&(identical(other.word, word) || other.word == word));
}


@override
int get hashCode {
    return Object.hash(runtimeType,word);
}

@override
String toString() {
    return 'PhraseRead.unknown(word: $word)';
}


}

/// @nodoc
abstract mixin class $PhraseUnknownCopyWith<$Res> implements $PhraseReadCopyWith<$Res> {
  factory $PhraseUnknownCopyWith(PhraseUnknown value, $Res Function(PhraseUnknown) _then) = _$PhraseUnknownCopyWithImpl;
@useResult
$Res call({
 String word
});




}
/// @nodoc
class _$PhraseUnknownCopyWithImpl<$Res>
    implements $PhraseUnknownCopyWith<$Res> {
  _$PhraseUnknownCopyWithImpl(this._self, this._then);

  final PhraseUnknown _self;
  final $Res Function(PhraseUnknown) _then;

/// Create a copy of PhraseRead
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? word = null,}) {
  return _then(PhraseUnknown(
null == word ? _self.word : word // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class PhraseChecksum implements PhraseRead {
  const PhraseChecksum();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PhraseChecksum);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'PhraseRead.checksum()';
}


}




// dart format on
