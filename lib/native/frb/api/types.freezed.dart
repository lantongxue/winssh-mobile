// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'types.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$EngineError {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is EngineError);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'EngineError()';
}


}

/// @nodoc
class $EngineErrorCopyWith<$Res>  {
$EngineErrorCopyWith(EngineError _, $Res Function(EngineError) __);
}


/// Adds pattern-matching-related methods to [EngineError].
extension EngineErrorPatterns on EngineError {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( EngineError_Message value)?  message,TResult Function( EngineError_Sftp value)?  sftp,TResult Function( EngineError_Unavailable value)?  unavailable,required TResult orElse(),}){
final _that = this;
switch (_that) {
case EngineError_Message() when message != null:
return message(_that);case EngineError_Sftp() when sftp != null:
return sftp(_that);case EngineError_Unavailable() when unavailable != null:
return unavailable(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( EngineError_Message value)  message,required TResult Function( EngineError_Sftp value)  sftp,required TResult Function( EngineError_Unavailable value)  unavailable,}){
final _that = this;
switch (_that) {
case EngineError_Message():
return message(_that);case EngineError_Sftp():
return sftp(_that);case EngineError_Unavailable():
return unavailable(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( EngineError_Message value)?  message,TResult? Function( EngineError_Sftp value)?  sftp,TResult? Function( EngineError_Unavailable value)?  unavailable,}){
final _that = this;
switch (_that) {
case EngineError_Message() when message != null:
return message(_that);case EngineError_Sftp() when sftp != null:
return sftp(_that);case EngineError_Unavailable() when unavailable != null:
return unavailable(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String message)?  message,TResult Function( String code)?  sftp,TResult Function( String capability)?  unavailable,required TResult orElse(),}) {final _that = this;
switch (_that) {
case EngineError_Message() when message != null:
return message(_that.message);case EngineError_Sftp() when sftp != null:
return sftp(_that.code);case EngineError_Unavailable() when unavailable != null:
return unavailable(_that.capability);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String message)  message,required TResult Function( String code)  sftp,required TResult Function( String capability)  unavailable,}) {final _that = this;
switch (_that) {
case EngineError_Message():
return message(_that.message);case EngineError_Sftp():
return sftp(_that.code);case EngineError_Unavailable():
return unavailable(_that.capability);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String message)?  message,TResult? Function( String code)?  sftp,TResult? Function( String capability)?  unavailable,}) {final _that = this;
switch (_that) {
case EngineError_Message() when message != null:
return message(_that.message);case EngineError_Sftp() when sftp != null:
return sftp(_that.code);case EngineError_Unavailable() when unavailable != null:
return unavailable(_that.capability);case _:
  return null;

}
}

}

/// @nodoc


class EngineError_Message extends EngineError {
  const EngineError_Message({required this.message}): super._();
  

 final  String message;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EngineError_MessageCopyWith<EngineError_Message> get copyWith => _$EngineError_MessageCopyWithImpl<EngineError_Message>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is EngineError_Message&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode {
    return Object.hash(runtimeType,message);
}

@override
String toString() {
    return 'EngineError.message(message: $message)';
}


}

/// @nodoc
abstract mixin class $EngineError_MessageCopyWith<$Res> implements $EngineErrorCopyWith<$Res> {
  factory $EngineError_MessageCopyWith(EngineError_Message value, $Res Function(EngineError_Message) _then) = _$EngineError_MessageCopyWithImpl;
@useResult
$Res call({
 String message
});




}
/// @nodoc
class _$EngineError_MessageCopyWithImpl<$Res>
    implements $EngineError_MessageCopyWith<$Res> {
  _$EngineError_MessageCopyWithImpl(this._self, this._then);

  final EngineError_Message _self;
  final $Res Function(EngineError_Message) _then;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? message = null,}) {
  return _then(EngineError_Message(
message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class EngineError_Sftp extends EngineError {
  const EngineError_Sftp({required this.code}): super._();
  

 final  String code;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EngineError_SftpCopyWith<EngineError_Sftp> get copyWith => _$EngineError_SftpCopyWithImpl<EngineError_Sftp>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is EngineError_Sftp&&(identical(other.code, code) || other.code == code));
}


@override
int get hashCode {
    return Object.hash(runtimeType,code);
}

@override
String toString() {
    return 'EngineError.sftp(code: $code)';
}


}

/// @nodoc
abstract mixin class $EngineError_SftpCopyWith<$Res> implements $EngineErrorCopyWith<$Res> {
  factory $EngineError_SftpCopyWith(EngineError_Sftp value, $Res Function(EngineError_Sftp) _then) = _$EngineError_SftpCopyWithImpl;
@useResult
$Res call({
 String code
});




}
/// @nodoc
class _$EngineError_SftpCopyWithImpl<$Res>
    implements $EngineError_SftpCopyWith<$Res> {
  _$EngineError_SftpCopyWithImpl(this._self, this._then);

  final EngineError_Sftp _self;
  final $Res Function(EngineError_Sftp) _then;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? code = null,}) {
  return _then(EngineError_Sftp(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class EngineError_Unavailable extends EngineError {
  const EngineError_Unavailable({required this.capability}): super._();
  

 final  String capability;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EngineError_UnavailableCopyWith<EngineError_Unavailable> get copyWith => _$EngineError_UnavailableCopyWithImpl<EngineError_Unavailable>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is EngineError_Unavailable&&(identical(other.capability, capability) || other.capability == capability));
}


@override
int get hashCode {
    return Object.hash(runtimeType,capability);
}

@override
String toString() {
    return 'EngineError.unavailable(capability: $capability)';
}


}

/// @nodoc
abstract mixin class $EngineError_UnavailableCopyWith<$Res> implements $EngineErrorCopyWith<$Res> {
  factory $EngineError_UnavailableCopyWith(EngineError_Unavailable value, $Res Function(EngineError_Unavailable) _then) = _$EngineError_UnavailableCopyWithImpl;
@useResult
$Res call({
 String capability
});




}
/// @nodoc
class _$EngineError_UnavailableCopyWithImpl<$Res>
    implements $EngineError_UnavailableCopyWith<$Res> {
  _$EngineError_UnavailableCopyWithImpl(this._self, this._then);

  final EngineError_Unavailable _self;
  final $Res Function(EngineError_Unavailable) _then;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? capability = null,}) {
  return _then(EngineError_Unavailable(
capability: null == capability ? _self.capability : capability // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$SessionEvent {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is SessionEvent);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'SessionEvent()';
}


}

/// @nodoc
class $SessionEventCopyWith<$Res>  {
$SessionEventCopyWith(SessionEvent _, $Res Function(SessionEvent) __);
}


/// Adds pattern-matching-related methods to [SessionEvent].
extension SessionEventPatterns on SessionEvent {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( SessionEvent_State value)?  state,TResult Function( SessionEvent_HostKey value)?  hostKey,TResult Function( SessionEvent_Auth value)?  auth,TResult Function( SessionEvent_Interactive value)?  interactive,TResult Function( SessionEvent_Data value)?  data,TResult Function( SessionEvent_Exit value)?  exit,required TResult orElse(),}){
final _that = this;
switch (_that) {
case SessionEvent_State() when state != null:
return state(_that);case SessionEvent_HostKey() when hostKey != null:
return hostKey(_that);case SessionEvent_Auth() when auth != null:
return auth(_that);case SessionEvent_Interactive() when interactive != null:
return interactive(_that);case SessionEvent_Data() when data != null:
return data(_that);case SessionEvent_Exit() when exit != null:
return exit(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( SessionEvent_State value)  state,required TResult Function( SessionEvent_HostKey value)  hostKey,required TResult Function( SessionEvent_Auth value)  auth,required TResult Function( SessionEvent_Interactive value)  interactive,required TResult Function( SessionEvent_Data value)  data,required TResult Function( SessionEvent_Exit value)  exit,}){
final _that = this;
switch (_that) {
case SessionEvent_State():
return state(_that);case SessionEvent_HostKey():
return hostKey(_that);case SessionEvent_Auth():
return auth(_that);case SessionEvent_Interactive():
return interactive(_that);case SessionEvent_Data():
return data(_that);case SessionEvent_Exit():
return exit(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( SessionEvent_State value)?  state,TResult? Function( SessionEvent_HostKey value)?  hostKey,TResult? Function( SessionEvent_Auth value)?  auth,TResult? Function( SessionEvent_Interactive value)?  interactive,TResult? Function( SessionEvent_Data value)?  data,TResult? Function( SessionEvent_Exit value)?  exit,}){
final _that = this;
switch (_that) {
case SessionEvent_State() when state != null:
return state(_that);case SessionEvent_HostKey() when hostKey != null:
return hostKey(_that);case SessionEvent_Auth() when auth != null:
return auth(_that);case SessionEvent_Interactive() when interactive != null:
return interactive(_that);case SessionEvent_Data() when data != null:
return data(_that);case SessionEvent_Exit() when exit != null:
return exit(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( SessionStateKind state,  String? reason)?  state,TResult Function( HostKeyStatusKind status,  String keyType,  String fingerprintSha256)?  hostKey,TResult Function( List<AuthMethodKind> methods,  String? failure)?  auth,TResult Function( String name,  String instruction,  List<InteractivePrompt> prompts)?  interactive,TResult Function( String data)?  data,TResult Function( int? code)?  exit,required TResult orElse(),}) {final _that = this;
switch (_that) {
case SessionEvent_State() when state != null:
return state(_that.state,_that.reason);case SessionEvent_HostKey() when hostKey != null:
return hostKey(_that.status,_that.keyType,_that.fingerprintSha256);case SessionEvent_Auth() when auth != null:
return auth(_that.methods,_that.failure);case SessionEvent_Interactive() when interactive != null:
return interactive(_that.name,_that.instruction,_that.prompts);case SessionEvent_Data() when data != null:
return data(_that.data);case SessionEvent_Exit() when exit != null:
return exit(_that.code);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( SessionStateKind state,  String? reason)  state,required TResult Function( HostKeyStatusKind status,  String keyType,  String fingerprintSha256)  hostKey,required TResult Function( List<AuthMethodKind> methods,  String? failure)  auth,required TResult Function( String name,  String instruction,  List<InteractivePrompt> prompts)  interactive,required TResult Function( String data)  data,required TResult Function( int? code)  exit,}) {final _that = this;
switch (_that) {
case SessionEvent_State():
return state(_that.state,_that.reason);case SessionEvent_HostKey():
return hostKey(_that.status,_that.keyType,_that.fingerprintSha256);case SessionEvent_Auth():
return auth(_that.methods,_that.failure);case SessionEvent_Interactive():
return interactive(_that.name,_that.instruction,_that.prompts);case SessionEvent_Data():
return data(_that.data);case SessionEvent_Exit():
return exit(_that.code);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( SessionStateKind state,  String? reason)?  state,TResult? Function( HostKeyStatusKind status,  String keyType,  String fingerprintSha256)?  hostKey,TResult? Function( List<AuthMethodKind> methods,  String? failure)?  auth,TResult? Function( String name,  String instruction,  List<InteractivePrompt> prompts)?  interactive,TResult? Function( String data)?  data,TResult? Function( int? code)?  exit,}) {final _that = this;
switch (_that) {
case SessionEvent_State() when state != null:
return state(_that.state,_that.reason);case SessionEvent_HostKey() when hostKey != null:
return hostKey(_that.status,_that.keyType,_that.fingerprintSha256);case SessionEvent_Auth() when auth != null:
return auth(_that.methods,_that.failure);case SessionEvent_Interactive() when interactive != null:
return interactive(_that.name,_that.instruction,_that.prompts);case SessionEvent_Data() when data != null:
return data(_that.data);case SessionEvent_Exit() when exit != null:
return exit(_that.code);case _:
  return null;

}
}

}

/// @nodoc


class SessionEvent_State extends SessionEvent {
  const SessionEvent_State({required this.state, this.reason}): super._();
  

 final  SessionStateKind state;
 final  String? reason;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SessionEvent_StateCopyWith<SessionEvent_State> get copyWith => _$SessionEvent_StateCopyWithImpl<SessionEvent_State>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is SessionEvent_State&&(identical(other.state, state) || other.state == state)&&(identical(other.reason, reason) || other.reason == reason));
}


@override
int get hashCode {
    return Object.hash(runtimeType,state,reason);
}

@override
String toString() {
    return 'SessionEvent.state(state: $state, reason: $reason)';
}


}

/// @nodoc
abstract mixin class $SessionEvent_StateCopyWith<$Res> implements $SessionEventCopyWith<$Res> {
  factory $SessionEvent_StateCopyWith(SessionEvent_State value, $Res Function(SessionEvent_State) _then) = _$SessionEvent_StateCopyWithImpl;
@useResult
$Res call({
 SessionStateKind state, String? reason
});




}
/// @nodoc
class _$SessionEvent_StateCopyWithImpl<$Res>
    implements $SessionEvent_StateCopyWith<$Res> {
  _$SessionEvent_StateCopyWithImpl(this._self, this._then);

  final SessionEvent_State _self;
  final $Res Function(SessionEvent_State) _then;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? state = null,Object? reason = freezed,}) {
  return _then(SessionEvent_State(
state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as SessionStateKind,reason: freezed == reason ? _self.reason : reason // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class SessionEvent_HostKey extends SessionEvent {
  const SessionEvent_HostKey({required this.status, required this.keyType, required this.fingerprintSha256}): super._();
  

 final  HostKeyStatusKind status;
 final  String keyType;
 final  String fingerprintSha256;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SessionEvent_HostKeyCopyWith<SessionEvent_HostKey> get copyWith => _$SessionEvent_HostKeyCopyWithImpl<SessionEvent_HostKey>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is SessionEvent_HostKey&&(identical(other.status, status) || other.status == status)&&(identical(other.keyType, keyType) || other.keyType == keyType)&&(identical(other.fingerprintSha256, fingerprintSha256) || other.fingerprintSha256 == fingerprintSha256));
}


@override
int get hashCode {
    return Object.hash(runtimeType,status,keyType,fingerprintSha256);
}

@override
String toString() {
    return 'SessionEvent.hostKey(status: $status, keyType: $keyType, fingerprintSha256: $fingerprintSha256)';
}


}

/// @nodoc
abstract mixin class $SessionEvent_HostKeyCopyWith<$Res> implements $SessionEventCopyWith<$Res> {
  factory $SessionEvent_HostKeyCopyWith(SessionEvent_HostKey value, $Res Function(SessionEvent_HostKey) _then) = _$SessionEvent_HostKeyCopyWithImpl;
@useResult
$Res call({
 HostKeyStatusKind status, String keyType, String fingerprintSha256
});




}
/// @nodoc
class _$SessionEvent_HostKeyCopyWithImpl<$Res>
    implements $SessionEvent_HostKeyCopyWith<$Res> {
  _$SessionEvent_HostKeyCopyWithImpl(this._self, this._then);

  final SessionEvent_HostKey _self;
  final $Res Function(SessionEvent_HostKey) _then;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? status = null,Object? keyType = null,Object? fingerprintSha256 = null,}) {
  return _then(SessionEvent_HostKey(
status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as HostKeyStatusKind,keyType: null == keyType ? _self.keyType : keyType // ignore: cast_nullable_to_non_nullable
as String,fingerprintSha256: null == fingerprintSha256 ? _self.fingerprintSha256 : fingerprintSha256 // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class SessionEvent_Auth extends SessionEvent {
  const SessionEvent_Auth({required  List<AuthMethodKind> methods, this.failure}): _methods = methods,super._();
  

 final  List<AuthMethodKind> _methods;
 List<AuthMethodKind> get methods {
  if (_methods is EqualUnmodifiableListView) return _methods;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_methods);
}

 final  String? failure;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SessionEvent_AuthCopyWith<SessionEvent_Auth> get copyWith => _$SessionEvent_AuthCopyWithImpl<SessionEvent_Auth>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is SessionEvent_Auth&&const DeepCollectionEquality().equals(other.methods, _methods)&&(identical(other.failure, failure) || other.failure == failure));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_methods),failure);
}

@override
String toString() {
    return 'SessionEvent.auth(methods: $methods, failure: $failure)';
}


}

/// @nodoc
abstract mixin class $SessionEvent_AuthCopyWith<$Res> implements $SessionEventCopyWith<$Res> {
  factory $SessionEvent_AuthCopyWith(SessionEvent_Auth value, $Res Function(SessionEvent_Auth) _then) = _$SessionEvent_AuthCopyWithImpl;
@useResult
$Res call({
 List<AuthMethodKind> methods, String? failure
});




}
/// @nodoc
class _$SessionEvent_AuthCopyWithImpl<$Res>
    implements $SessionEvent_AuthCopyWith<$Res> {
  _$SessionEvent_AuthCopyWithImpl(this._self, this._then);

  final SessionEvent_Auth _self;
  final $Res Function(SessionEvent_Auth) _then;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? methods = null,Object? failure = freezed,}) {
  return _then(SessionEvent_Auth(
methods: null == methods ? _self._methods : methods // ignore: cast_nullable_to_non_nullable
as List<AuthMethodKind>,failure: freezed == failure ? _self.failure : failure // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class SessionEvent_Interactive extends SessionEvent {
  const SessionEvent_Interactive({required this.name, required this.instruction, required  List<InteractivePrompt> prompts}): _prompts = prompts,super._();
  

 final  String name;
 final  String instruction;
 final  List<InteractivePrompt> _prompts;
 List<InteractivePrompt> get prompts {
  if (_prompts is EqualUnmodifiableListView) return _prompts;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_prompts);
}


/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SessionEvent_InteractiveCopyWith<SessionEvent_Interactive> get copyWith => _$SessionEvent_InteractiveCopyWithImpl<SessionEvent_Interactive>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is SessionEvent_Interactive&&(identical(other.name, name) || other.name == name)&&(identical(other.instruction, instruction) || other.instruction == instruction)&&const DeepCollectionEquality().equals(other.prompts, _prompts));
}


@override
int get hashCode {
    return Object.hash(runtimeType,name,instruction,const DeepCollectionEquality().hash(_prompts));
}

@override
String toString() {
    return 'SessionEvent.interactive(name: $name, instruction: $instruction, prompts: $prompts)';
}


}

/// @nodoc
abstract mixin class $SessionEvent_InteractiveCopyWith<$Res> implements $SessionEventCopyWith<$Res> {
  factory $SessionEvent_InteractiveCopyWith(SessionEvent_Interactive value, $Res Function(SessionEvent_Interactive) _then) = _$SessionEvent_InteractiveCopyWithImpl;
@useResult
$Res call({
 String name, String instruction, List<InteractivePrompt> prompts
});




}
/// @nodoc
class _$SessionEvent_InteractiveCopyWithImpl<$Res>
    implements $SessionEvent_InteractiveCopyWith<$Res> {
  _$SessionEvent_InteractiveCopyWithImpl(this._self, this._then);

  final SessionEvent_Interactive _self;
  final $Res Function(SessionEvent_Interactive) _then;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? name = null,Object? instruction = null,Object? prompts = null,}) {
  return _then(SessionEvent_Interactive(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,instruction: null == instruction ? _self.instruction : instruction // ignore: cast_nullable_to_non_nullable
as String,prompts: null == prompts ? _self._prompts : prompts // ignore: cast_nullable_to_non_nullable
as List<InteractivePrompt>,
  ));
}


}

/// @nodoc


class SessionEvent_Data extends SessionEvent {
  const SessionEvent_Data({required this.data}): super._();
  

 final  String data;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SessionEvent_DataCopyWith<SessionEvent_Data> get copyWith => _$SessionEvent_DataCopyWithImpl<SessionEvent_Data>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is SessionEvent_Data&&(identical(other.data, data) || other.data == data));
}


@override
int get hashCode {
    return Object.hash(runtimeType,data);
}

@override
String toString() {
    return 'SessionEvent.data(data: $data)';
}


}

/// @nodoc
abstract mixin class $SessionEvent_DataCopyWith<$Res> implements $SessionEventCopyWith<$Res> {
  factory $SessionEvent_DataCopyWith(SessionEvent_Data value, $Res Function(SessionEvent_Data) _then) = _$SessionEvent_DataCopyWithImpl;
@useResult
$Res call({
 String data
});




}
/// @nodoc
class _$SessionEvent_DataCopyWithImpl<$Res>
    implements $SessionEvent_DataCopyWith<$Res> {
  _$SessionEvent_DataCopyWithImpl(this._self, this._then);

  final SessionEvent_Data _self;
  final $Res Function(SessionEvent_Data) _then;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? data = null,}) {
  return _then(SessionEvent_Data(
data: null == data ? _self.data : data // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class SessionEvent_Exit extends SessionEvent {
  const SessionEvent_Exit({this.code}): super._();
  

 final  int? code;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SessionEvent_ExitCopyWith<SessionEvent_Exit> get copyWith => _$SessionEvent_ExitCopyWithImpl<SessionEvent_Exit>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is SessionEvent_Exit&&(identical(other.code, code) || other.code == code));
}


@override
int get hashCode {
    return Object.hash(runtimeType,code);
}

@override
String toString() {
    return 'SessionEvent.exit(code: $code)';
}


}

/// @nodoc
abstract mixin class $SessionEvent_ExitCopyWith<$Res> implements $SessionEventCopyWith<$Res> {
  factory $SessionEvent_ExitCopyWith(SessionEvent_Exit value, $Res Function(SessionEvent_Exit) _then) = _$SessionEvent_ExitCopyWithImpl;
@useResult
$Res call({
 int? code
});




}
/// @nodoc
class _$SessionEvent_ExitCopyWithImpl<$Res>
    implements $SessionEvent_ExitCopyWith<$Res> {
  _$SessionEvent_ExitCopyWithImpl(this._self, this._then);

  final SessionEvent_Exit _self;
  final $Res Function(SessionEvent_Exit) _then;

/// Create a copy of SessionEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? code = freezed,}) {
  return _then(SessionEvent_Exit(
code: freezed == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

// dart format on
