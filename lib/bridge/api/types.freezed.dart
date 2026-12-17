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
mixin _$AgentUiEvent {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AgentUiEvent);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'AgentUiEvent()';
}


}

/// @nodoc
class $AgentUiEventCopyWith<$Res>  {
$AgentUiEventCopyWith(AgentUiEvent _, $Res Function(AgentUiEvent) __);
}


/// Adds pattern-matching-related methods to [AgentUiEvent].
extension AgentUiEventPatterns on AgentUiEvent {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( AgentUiEvent_Attached value)?  attached,TResult Function( AgentUiEvent_RawPtyChunk value)?  rawPtyChunk,TResult Function( AgentUiEvent_PromptDetected value)?  promptDetected,TResult Function( AgentUiEvent_PromptCleared value)?  promptCleared,TResult Function( AgentUiEvent_OutputSummary value)?  outputSummary,required TResult orElse(),}){
final _that = this;
switch (_that) {
case AgentUiEvent_Attached() when attached != null:
return attached(_that);case AgentUiEvent_RawPtyChunk() when rawPtyChunk != null:
return rawPtyChunk(_that);case AgentUiEvent_PromptDetected() when promptDetected != null:
return promptDetected(_that);case AgentUiEvent_PromptCleared() when promptCleared != null:
return promptCleared(_that);case AgentUiEvent_OutputSummary() when outputSummary != null:
return outputSummary(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( AgentUiEvent_Attached value)  attached,required TResult Function( AgentUiEvent_RawPtyChunk value)  rawPtyChunk,required TResult Function( AgentUiEvent_PromptDetected value)  promptDetected,required TResult Function( AgentUiEvent_PromptCleared value)  promptCleared,required TResult Function( AgentUiEvent_OutputSummary value)  outputSummary,}){
final _that = this;
switch (_that) {
case AgentUiEvent_Attached():
return attached(_that);case AgentUiEvent_RawPtyChunk():
return rawPtyChunk(_that);case AgentUiEvent_PromptDetected():
return promptDetected(_that);case AgentUiEvent_PromptCleared():
return promptCleared(_that);case AgentUiEvent_OutputSummary():
return outputSummary(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( AgentUiEvent_Attached value)?  attached,TResult? Function( AgentUiEvent_RawPtyChunk value)?  rawPtyChunk,TResult? Function( AgentUiEvent_PromptDetected value)?  promptDetected,TResult? Function( AgentUiEvent_PromptCleared value)?  promptCleared,TResult? Function( AgentUiEvent_OutputSummary value)?  outputSummary,}){
final _that = this;
switch (_that) {
case AgentUiEvent_Attached() when attached != null:
return attached(_that);case AgentUiEvent_RawPtyChunk() when rawPtyChunk != null:
return rawPtyChunk(_that);case AgentUiEvent_PromptDetected() when promptDetected != null:
return promptDetected(_that);case AgentUiEvent_PromptCleared() when promptCleared != null:
return promptCleared(_that);case AgentUiEvent_OutputSummary() when outputSummary != null:
return outputSummary(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  attached,TResult Function( Uint8List field0)?  rawPtyChunk,TResult Function( String promptType,  String summary)?  promptDetected,TResult Function()?  promptCleared,TResult Function( String summary,  String diff)?  outputSummary,required TResult orElse(),}) {final _that = this;
switch (_that) {
case AgentUiEvent_Attached() when attached != null:
return attached();case AgentUiEvent_RawPtyChunk() when rawPtyChunk != null:
return rawPtyChunk(_that.field0);case AgentUiEvent_PromptDetected() when promptDetected != null:
return promptDetected(_that.promptType,_that.summary);case AgentUiEvent_PromptCleared() when promptCleared != null:
return promptCleared();case AgentUiEvent_OutputSummary() when outputSummary != null:
return outputSummary(_that.summary,_that.diff);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  attached,required TResult Function( Uint8List field0)  rawPtyChunk,required TResult Function( String promptType,  String summary)  promptDetected,required TResult Function()  promptCleared,required TResult Function( String summary,  String diff)  outputSummary,}) {final _that = this;
switch (_that) {
case AgentUiEvent_Attached():
return attached();case AgentUiEvent_RawPtyChunk():
return rawPtyChunk(_that.field0);case AgentUiEvent_PromptDetected():
return promptDetected(_that.promptType,_that.summary);case AgentUiEvent_PromptCleared():
return promptCleared();case AgentUiEvent_OutputSummary():
return outputSummary(_that.summary,_that.diff);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  attached,TResult? Function( Uint8List field0)?  rawPtyChunk,TResult? Function( String promptType,  String summary)?  promptDetected,TResult? Function()?  promptCleared,TResult? Function( String summary,  String diff)?  outputSummary,}) {final _that = this;
switch (_that) {
case AgentUiEvent_Attached() when attached != null:
return attached();case AgentUiEvent_RawPtyChunk() when rawPtyChunk != null:
return rawPtyChunk(_that.field0);case AgentUiEvent_PromptDetected() when promptDetected != null:
return promptDetected(_that.promptType,_that.summary);case AgentUiEvent_PromptCleared() when promptCleared != null:
return promptCleared();case AgentUiEvent_OutputSummary() when outputSummary != null:
return outputSummary(_that.summary,_that.diff);case _:
  return null;

}
}

}

/// @nodoc


class AgentUiEvent_Attached extends AgentUiEvent {
  const AgentUiEvent_Attached(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AgentUiEvent_Attached);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'AgentUiEvent.attached()';
}


}




/// @nodoc


class AgentUiEvent_RawPtyChunk extends AgentUiEvent {
  const AgentUiEvent_RawPtyChunk(this.field0): super._();
  

 final  Uint8List field0;

/// Create a copy of AgentUiEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AgentUiEvent_RawPtyChunkCopyWith<AgentUiEvent_RawPtyChunk> get copyWith => _$AgentUiEvent_RawPtyChunkCopyWithImpl<AgentUiEvent_RawPtyChunk>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AgentUiEvent_RawPtyChunk&&const DeepCollectionEquality().equals(other.field0, field0));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(field0));
}

@override
String toString() {
    return 'AgentUiEvent.rawPtyChunk(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $AgentUiEvent_RawPtyChunkCopyWith<$Res> implements $AgentUiEventCopyWith<$Res> {
  factory $AgentUiEvent_RawPtyChunkCopyWith(AgentUiEvent_RawPtyChunk value, $Res Function(AgentUiEvent_RawPtyChunk) _then) = _$AgentUiEvent_RawPtyChunkCopyWithImpl;
@useResult
$Res call({
 Uint8List field0
});




}
/// @nodoc
class _$AgentUiEvent_RawPtyChunkCopyWithImpl<$Res>
    implements $AgentUiEvent_RawPtyChunkCopyWith<$Res> {
  _$AgentUiEvent_RawPtyChunkCopyWithImpl(this._self, this._then);

  final AgentUiEvent_RawPtyChunk _self;
  final $Res Function(AgentUiEvent_RawPtyChunk) _then;

/// Create a copy of AgentUiEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(AgentUiEvent_RawPtyChunk(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as Uint8List,
  ));
}


}

/// @nodoc


class AgentUiEvent_PromptDetected extends AgentUiEvent {
  const AgentUiEvent_PromptDetected({required this.promptType, required this.summary}): super._();
  

 final  String promptType;
 final  String summary;

/// Create a copy of AgentUiEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AgentUiEvent_PromptDetectedCopyWith<AgentUiEvent_PromptDetected> get copyWith => _$AgentUiEvent_PromptDetectedCopyWithImpl<AgentUiEvent_PromptDetected>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AgentUiEvent_PromptDetected&&(identical(other.promptType, promptType) || other.promptType == promptType)&&(identical(other.summary, summary) || other.summary == summary));
}


@override
int get hashCode {
    return Object.hash(runtimeType,promptType,summary);
}

@override
String toString() {
    return 'AgentUiEvent.promptDetected(promptType: $promptType, summary: $summary)';
}


}

/// @nodoc
abstract mixin class $AgentUiEvent_PromptDetectedCopyWith<$Res> implements $AgentUiEventCopyWith<$Res> {
  factory $AgentUiEvent_PromptDetectedCopyWith(AgentUiEvent_PromptDetected value, $Res Function(AgentUiEvent_PromptDetected) _then) = _$AgentUiEvent_PromptDetectedCopyWithImpl;
@useResult
$Res call({
 String promptType, String summary
});




}
/// @nodoc
class _$AgentUiEvent_PromptDetectedCopyWithImpl<$Res>
    implements $AgentUiEvent_PromptDetectedCopyWith<$Res> {
  _$AgentUiEvent_PromptDetectedCopyWithImpl(this._self, this._then);

  final AgentUiEvent_PromptDetected _self;
  final $Res Function(AgentUiEvent_PromptDetected) _then;

/// Create a copy of AgentUiEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? promptType = null,Object? summary = null,}) {
  return _then(AgentUiEvent_PromptDetected(
promptType: null == promptType ? _self.promptType : promptType // ignore: cast_nullable_to_non_nullable
as String,summary: null == summary ? _self.summary : summary // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class AgentUiEvent_PromptCleared extends AgentUiEvent {
  const AgentUiEvent_PromptCleared(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AgentUiEvent_PromptCleared);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'AgentUiEvent.promptCleared()';
}


}




/// @nodoc


class AgentUiEvent_OutputSummary extends AgentUiEvent {
  const AgentUiEvent_OutputSummary({required this.summary, required this.diff}): super._();
  

 final  String summary;
 final  String diff;

/// Create a copy of AgentUiEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AgentUiEvent_OutputSummaryCopyWith<AgentUiEvent_OutputSummary> get copyWith => _$AgentUiEvent_OutputSummaryCopyWithImpl<AgentUiEvent_OutputSummary>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is AgentUiEvent_OutputSummary&&(identical(other.summary, summary) || other.summary == summary)&&(identical(other.diff, diff) || other.diff == diff));
}


@override
int get hashCode {
    return Object.hash(runtimeType,summary,diff);
}

@override
String toString() {
    return 'AgentUiEvent.outputSummary(summary: $summary, diff: $diff)';
}


}

/// @nodoc
abstract mixin class $AgentUiEvent_OutputSummaryCopyWith<$Res> implements $AgentUiEventCopyWith<$Res> {
  factory $AgentUiEvent_OutputSummaryCopyWith(AgentUiEvent_OutputSummary value, $Res Function(AgentUiEvent_OutputSummary) _then) = _$AgentUiEvent_OutputSummaryCopyWithImpl;
@useResult
$Res call({
 String summary, String diff
});




}
/// @nodoc
class _$AgentUiEvent_OutputSummaryCopyWithImpl<$Res>
    implements $AgentUiEvent_OutputSummaryCopyWith<$Res> {
  _$AgentUiEvent_OutputSummaryCopyWithImpl(this._self, this._then);

  final AgentUiEvent_OutputSummary _self;
  final $Res Function(AgentUiEvent_OutputSummary) _then;

/// Create a copy of AgentUiEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? summary = null,Object? diff = null,}) {
  return _then(AgentUiEvent_OutputSummary(
summary: null == summary ? _self.summary : summary // ignore: cast_nullable_to_non_nullable
as String,diff: null == diff ? _self.diff : diff // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$CommandStreamEvent {

 Object get field0;



@override
bool operator ==(Object other) {
  final _this = this as CommandStreamEvent;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CommandStreamEvent&&const DeepCollectionEquality().equals(other.field0, _this.field0));
}


@override
int get hashCode {
  final _this = this as CommandStreamEvent;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.field0));
}

@override
String toString() {
  final _this = this as CommandStreamEvent;
  return 'CommandStreamEvent(field0: ${_this.field0})';
}


}

/// @nodoc
class $CommandStreamEventCopyWith<$Res>  {
$CommandStreamEventCopyWith(CommandStreamEvent _, $Res Function(CommandStreamEvent) __);
}


/// Adds pattern-matching-related methods to [CommandStreamEvent].
extension CommandStreamEventPatterns on CommandStreamEvent {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( CommandStreamEvent_Stdout value)?  stdout,TResult Function( CommandStreamEvent_Stderr value)?  stderr,TResult Function( CommandStreamEvent_Finished value)?  finished,TResult Function( CommandStreamEvent_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case CommandStreamEvent_Stdout() when stdout != null:
return stdout(_that);case CommandStreamEvent_Stderr() when stderr != null:
return stderr(_that);case CommandStreamEvent_Finished() when finished != null:
return finished(_that);case CommandStreamEvent_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( CommandStreamEvent_Stdout value)  stdout,required TResult Function( CommandStreamEvent_Stderr value)  stderr,required TResult Function( CommandStreamEvent_Finished value)  finished,required TResult Function( CommandStreamEvent_Failed value)  failed,}){
final _that = this;
switch (_that) {
case CommandStreamEvent_Stdout():
return stdout(_that);case CommandStreamEvent_Stderr():
return stderr(_that);case CommandStreamEvent_Finished():
return finished(_that);case CommandStreamEvent_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( CommandStreamEvent_Stdout value)?  stdout,TResult? Function( CommandStreamEvent_Stderr value)?  stderr,TResult? Function( CommandStreamEvent_Finished value)?  finished,TResult? Function( CommandStreamEvent_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case CommandStreamEvent_Stdout() when stdout != null:
return stdout(_that);case CommandStreamEvent_Stderr() when stderr != null:
return stderr(_that);case CommandStreamEvent_Finished() when finished != null:
return finished(_that);case CommandStreamEvent_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( Uint8List field0)?  stdout,TResult Function( Uint8List field0)?  stderr,TResult Function( CommandBlockResult field0)?  finished,TResult Function( String field0)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case CommandStreamEvent_Stdout() when stdout != null:
return stdout(_that.field0);case CommandStreamEvent_Stderr() when stderr != null:
return stderr(_that.field0);case CommandStreamEvent_Finished() when finished != null:
return finished(_that.field0);case CommandStreamEvent_Failed() when failed != null:
return failed(_that.field0);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( Uint8List field0)  stdout,required TResult Function( Uint8List field0)  stderr,required TResult Function( CommandBlockResult field0)  finished,required TResult Function( String field0)  failed,}) {final _that = this;
switch (_that) {
case CommandStreamEvent_Stdout():
return stdout(_that.field0);case CommandStreamEvent_Stderr():
return stderr(_that.field0);case CommandStreamEvent_Finished():
return finished(_that.field0);case CommandStreamEvent_Failed():
return failed(_that.field0);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( Uint8List field0)?  stdout,TResult? Function( Uint8List field0)?  stderr,TResult? Function( CommandBlockResult field0)?  finished,TResult? Function( String field0)?  failed,}) {final _that = this;
switch (_that) {
case CommandStreamEvent_Stdout() when stdout != null:
return stdout(_that.field0);case CommandStreamEvent_Stderr() when stderr != null:
return stderr(_that.field0);case CommandStreamEvent_Finished() when finished != null:
return finished(_that.field0);case CommandStreamEvent_Failed() when failed != null:
return failed(_that.field0);case _:
  return null;

}
}

}

/// @nodoc


class CommandStreamEvent_Stdout extends CommandStreamEvent {
  const CommandStreamEvent_Stdout(this.field0): super._();
  

@override final  Uint8List field0;

/// Create a copy of CommandStreamEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CommandStreamEvent_StdoutCopyWith<CommandStreamEvent_Stdout> get copyWith => _$CommandStreamEvent_StdoutCopyWithImpl<CommandStreamEvent_Stdout>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CommandStreamEvent_Stdout&&const DeepCollectionEquality().equals(other.field0, field0));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(field0));
}

@override
String toString() {
    return 'CommandStreamEvent.stdout(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $CommandStreamEvent_StdoutCopyWith<$Res> implements $CommandStreamEventCopyWith<$Res> {
  factory $CommandStreamEvent_StdoutCopyWith(CommandStreamEvent_Stdout value, $Res Function(CommandStreamEvent_Stdout) _then) = _$CommandStreamEvent_StdoutCopyWithImpl;
@useResult
$Res call({
 Uint8List field0
});




}
/// @nodoc
class _$CommandStreamEvent_StdoutCopyWithImpl<$Res>
    implements $CommandStreamEvent_StdoutCopyWith<$Res> {
  _$CommandStreamEvent_StdoutCopyWithImpl(this._self, this._then);

  final CommandStreamEvent_Stdout _self;
  final $Res Function(CommandStreamEvent_Stdout) _then;

/// Create a copy of CommandStreamEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(CommandStreamEvent_Stdout(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as Uint8List,
  ));
}


}

/// @nodoc


class CommandStreamEvent_Stderr extends CommandStreamEvent {
  const CommandStreamEvent_Stderr(this.field0): super._();
  

@override final  Uint8List field0;

/// Create a copy of CommandStreamEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CommandStreamEvent_StderrCopyWith<CommandStreamEvent_Stderr> get copyWith => _$CommandStreamEvent_StderrCopyWithImpl<CommandStreamEvent_Stderr>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CommandStreamEvent_Stderr&&const DeepCollectionEquality().equals(other.field0, field0));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(field0));
}

@override
String toString() {
    return 'CommandStreamEvent.stderr(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $CommandStreamEvent_StderrCopyWith<$Res> implements $CommandStreamEventCopyWith<$Res> {
  factory $CommandStreamEvent_StderrCopyWith(CommandStreamEvent_Stderr value, $Res Function(CommandStreamEvent_Stderr) _then) = _$CommandStreamEvent_StderrCopyWithImpl;
@useResult
$Res call({
 Uint8List field0
});




}
/// @nodoc
class _$CommandStreamEvent_StderrCopyWithImpl<$Res>
    implements $CommandStreamEvent_StderrCopyWith<$Res> {
  _$CommandStreamEvent_StderrCopyWithImpl(this._self, this._then);

  final CommandStreamEvent_Stderr _self;
  final $Res Function(CommandStreamEvent_Stderr) _then;

/// Create a copy of CommandStreamEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(CommandStreamEvent_Stderr(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as Uint8List,
  ));
}


}

/// @nodoc


class CommandStreamEvent_Finished extends CommandStreamEvent {
  const CommandStreamEvent_Finished(this.field0): super._();
  

@override final  CommandBlockResult field0;

/// Create a copy of CommandStreamEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CommandStreamEvent_FinishedCopyWith<CommandStreamEvent_Finished> get copyWith => _$CommandStreamEvent_FinishedCopyWithImpl<CommandStreamEvent_Finished>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CommandStreamEvent_Finished&&(identical(other.field0, field0) || other.field0 == field0));
}


@override
int get hashCode {
    return Object.hash(runtimeType,field0);
}

@override
String toString() {
    return 'CommandStreamEvent.finished(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $CommandStreamEvent_FinishedCopyWith<$Res> implements $CommandStreamEventCopyWith<$Res> {
  factory $CommandStreamEvent_FinishedCopyWith(CommandStreamEvent_Finished value, $Res Function(CommandStreamEvent_Finished) _then) = _$CommandStreamEvent_FinishedCopyWithImpl;
@useResult
$Res call({
 CommandBlockResult field0
});




}
/// @nodoc
class _$CommandStreamEvent_FinishedCopyWithImpl<$Res>
    implements $CommandStreamEvent_FinishedCopyWith<$Res> {
  _$CommandStreamEvent_FinishedCopyWithImpl(this._self, this._then);

  final CommandStreamEvent_Finished _self;
  final $Res Function(CommandStreamEvent_Finished) _then;

/// Create a copy of CommandStreamEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(CommandStreamEvent_Finished(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as CommandBlockResult,
  ));
}


}

/// @nodoc


class CommandStreamEvent_Failed extends CommandStreamEvent {
  const CommandStreamEvent_Failed(this.field0): super._();
  

@override final  String field0;

/// Create a copy of CommandStreamEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CommandStreamEvent_FailedCopyWith<CommandStreamEvent_Failed> get copyWith => _$CommandStreamEvent_FailedCopyWithImpl<CommandStreamEvent_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CommandStreamEvent_Failed&&(identical(other.field0, field0) || other.field0 == field0));
}


@override
int get hashCode {
    return Object.hash(runtimeType,field0);
}

@override
String toString() {
    return 'CommandStreamEvent.failed(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $CommandStreamEvent_FailedCopyWith<$Res> implements $CommandStreamEventCopyWith<$Res> {
  factory $CommandStreamEvent_FailedCopyWith(CommandStreamEvent_Failed value, $Res Function(CommandStreamEvent_Failed) _then) = _$CommandStreamEvent_FailedCopyWithImpl;
@useResult
$Res call({
 String field0
});




}
/// @nodoc
class _$CommandStreamEvent_FailedCopyWithImpl<$Res>
    implements $CommandStreamEvent_FailedCopyWith<$Res> {
  _$CommandStreamEvent_FailedCopyWithImpl(this._self, this._then);

  final CommandStreamEvent_Failed _self;
  final $Res Function(CommandStreamEvent_Failed) _then;

/// Create a copy of CommandStreamEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(CommandStreamEvent_Failed(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$ConnectionState {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ConnectionState);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'ConnectionState()';
}


}

/// @nodoc
class $ConnectionStateCopyWith<$Res>  {
$ConnectionStateCopyWith(ConnectionState _, $Res Function(ConnectionState) __);
}


/// Adds pattern-matching-related methods to [ConnectionState].
extension ConnectionStatePatterns on ConnectionState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( ConnectionState_Disconnected value)?  disconnected,TResult Function( ConnectionState_Connecting value)?  connecting,TResult Function( ConnectionState_Connected value)?  connected,TResult Function( ConnectionState_Reconnecting value)?  reconnecting,TResult Function( ConnectionState_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case ConnectionState_Disconnected() when disconnected != null:
return disconnected(_that);case ConnectionState_Connecting() when connecting != null:
return connecting(_that);case ConnectionState_Connected() when connected != null:
return connected(_that);case ConnectionState_Reconnecting() when reconnecting != null:
return reconnecting(_that);case ConnectionState_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( ConnectionState_Disconnected value)  disconnected,required TResult Function( ConnectionState_Connecting value)  connecting,required TResult Function( ConnectionState_Connected value)  connected,required TResult Function( ConnectionState_Reconnecting value)  reconnecting,required TResult Function( ConnectionState_Failed value)  failed,}){
final _that = this;
switch (_that) {
case ConnectionState_Disconnected():
return disconnected(_that);case ConnectionState_Connecting():
return connecting(_that);case ConnectionState_Connected():
return connected(_that);case ConnectionState_Reconnecting():
return reconnecting(_that);case ConnectionState_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( ConnectionState_Disconnected value)?  disconnected,TResult? Function( ConnectionState_Connecting value)?  connecting,TResult? Function( ConnectionState_Connected value)?  connected,TResult? Function( ConnectionState_Reconnecting value)?  reconnecting,TResult? Function( ConnectionState_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case ConnectionState_Disconnected() when disconnected != null:
return disconnected(_that);case ConnectionState_Connecting() when connecting != null:
return connecting(_that);case ConnectionState_Connected() when connected != null:
return connected(_that);case ConnectionState_Reconnecting() when reconnecting != null:
return reconnecting(_that);case ConnectionState_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  disconnected,TResult Function()?  connecting,TResult Function()?  connected,TResult Function( int attempt)?  reconnecting,TResult Function( String reason)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case ConnectionState_Disconnected() when disconnected != null:
return disconnected();case ConnectionState_Connecting() when connecting != null:
return connecting();case ConnectionState_Connected() when connected != null:
return connected();case ConnectionState_Reconnecting() when reconnecting != null:
return reconnecting(_that.attempt);case ConnectionState_Failed() when failed != null:
return failed(_that.reason);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  disconnected,required TResult Function()  connecting,required TResult Function()  connected,required TResult Function( int attempt)  reconnecting,required TResult Function( String reason)  failed,}) {final _that = this;
switch (_that) {
case ConnectionState_Disconnected():
return disconnected();case ConnectionState_Connecting():
return connecting();case ConnectionState_Connected():
return connected();case ConnectionState_Reconnecting():
return reconnecting(_that.attempt);case ConnectionState_Failed():
return failed(_that.reason);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  disconnected,TResult? Function()?  connecting,TResult? Function()?  connected,TResult? Function( int attempt)?  reconnecting,TResult? Function( String reason)?  failed,}) {final _that = this;
switch (_that) {
case ConnectionState_Disconnected() when disconnected != null:
return disconnected();case ConnectionState_Connecting() when connecting != null:
return connecting();case ConnectionState_Connected() when connected != null:
return connected();case ConnectionState_Reconnecting() when reconnecting != null:
return reconnecting(_that.attempt);case ConnectionState_Failed() when failed != null:
return failed(_that.reason);case _:
  return null;

}
}

}

/// @nodoc


class ConnectionState_Disconnected extends ConnectionState {
  const ConnectionState_Disconnected(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ConnectionState_Disconnected);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'ConnectionState.disconnected()';
}


}




/// @nodoc


class ConnectionState_Connecting extends ConnectionState {
  const ConnectionState_Connecting(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ConnectionState_Connecting);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'ConnectionState.connecting()';
}


}




/// @nodoc


class ConnectionState_Connected extends ConnectionState {
  const ConnectionState_Connected(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ConnectionState_Connected);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'ConnectionState.connected()';
}


}




/// @nodoc


class ConnectionState_Reconnecting extends ConnectionState {
  const ConnectionState_Reconnecting({required this.attempt}): super._();
  

 final  int attempt;

/// Create a copy of ConnectionState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ConnectionState_ReconnectingCopyWith<ConnectionState_Reconnecting> get copyWith => _$ConnectionState_ReconnectingCopyWithImpl<ConnectionState_Reconnecting>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ConnectionState_Reconnecting&&(identical(other.attempt, attempt) || other.attempt == attempt));
}


@override
int get hashCode {
    return Object.hash(runtimeType,attempt);
}

@override
String toString() {
    return 'ConnectionState.reconnecting(attempt: $attempt)';
}


}

/// @nodoc
abstract mixin class $ConnectionState_ReconnectingCopyWith<$Res> implements $ConnectionStateCopyWith<$Res> {
  factory $ConnectionState_ReconnectingCopyWith(ConnectionState_Reconnecting value, $Res Function(ConnectionState_Reconnecting) _then) = _$ConnectionState_ReconnectingCopyWithImpl;
@useResult
$Res call({
 int attempt
});




}
/// @nodoc
class _$ConnectionState_ReconnectingCopyWithImpl<$Res>
    implements $ConnectionState_ReconnectingCopyWith<$Res> {
  _$ConnectionState_ReconnectingCopyWithImpl(this._self, this._then);

  final ConnectionState_Reconnecting _self;
  final $Res Function(ConnectionState_Reconnecting) _then;

/// Create a copy of ConnectionState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? attempt = null,}) {
  return _then(ConnectionState_Reconnecting(
attempt: null == attempt ? _self.attempt : attempt // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class ConnectionState_Failed extends ConnectionState {
  const ConnectionState_Failed({required this.reason}): super._();
  

 final  String reason;

/// Create a copy of ConnectionState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ConnectionState_FailedCopyWith<ConnectionState_Failed> get copyWith => _$ConnectionState_FailedCopyWithImpl<ConnectionState_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ConnectionState_Failed&&(identical(other.reason, reason) || other.reason == reason));
}


@override
int get hashCode {
    return Object.hash(runtimeType,reason);
}

@override
String toString() {
    return 'ConnectionState.failed(reason: $reason)';
}


}

/// @nodoc
abstract mixin class $ConnectionState_FailedCopyWith<$Res> implements $ConnectionStateCopyWith<$Res> {
  factory $ConnectionState_FailedCopyWith(ConnectionState_Failed value, $Res Function(ConnectionState_Failed) _then) = _$ConnectionState_FailedCopyWithImpl;
@useResult
$Res call({
 String reason
});




}
/// @nodoc
class _$ConnectionState_FailedCopyWithImpl<$Res>
    implements $ConnectionState_FailedCopyWith<$Res> {
  _$ConnectionState_FailedCopyWithImpl(this._self, this._then);

  final ConnectionState_Failed _self;
  final $Res Function(ConnectionState_Failed) _then;

/// Create a copy of ConnectionState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? reason = null,}) {
  return _then(ConnectionState_Failed(
reason: null == reason ? _self.reason : reason // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
