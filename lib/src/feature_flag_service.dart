import 'dart:async';

import 'feature_flag.dart';
import 'flag_context.dart';
import 'flag_rule_parser.dart';
import 'flag_source.dart';

/// Callback supplying the current [FlagContext] on demand.
typedef FlagContextProvider = FlagContext Function();

/// Error observer invoked when source operations or flag parsing fail.
typedef FlagErrorHandler = void Function(
  String key,
  Object error,
  StackTrace stackTrace,
);

/// Evaluates feature flags from a [FlagSource] against a [FlagContext].
///
/// By contract, [FeatureFlagService] never throws during [init], [refresh],
/// [isEnabled], or [evaluate]: any unreadable or malformed remote value falls
/// back safely to the flag's [FeatureFlag.defaultValue] and is optionally
/// reported via [onError].
class FeatureFlagService {
  /// Creates a [FeatureFlagService].
  ///
  /// Supply either a dynamic [contextProvider] (evaluated on each lookup) or
  /// manage the context imperatively via [initialContext] + [updateContext].
  /// When [contextProvider] is provided, it takes precedence over the stored
  /// context unless an explicit `context` override is passed to [isEnabled] /
  /// [evaluate].
  FeatureFlagService({
    required this._source,
    this._contextProvider,
    FlagContext initialContext = const FlagContext(),
    this._parser = const FlagRuleParser(),
    this._onError,
  }) : _context = initialContext {
    _sourceSubscription = _source.onChanges.listen((_) {
      if (!_changes.isClosed) _changes.add(null);
    });
  }

  final FlagSource _source;
  final FlagContextProvider? _contextProvider;
  final FlagRuleParser _parser;
  final FlagErrorHandler? _onError;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  StreamSubscription<void>? _sourceSubscription;

  FlagContext _context;

  /// Current evaluation context.
  FlagContext get context => _contextProvider?.call() ?? _context;

  /// Emits whenever the underlying [FlagSource] updates or [updateContext] is
  /// called.
  Stream<void> get onChanges => _changes.stream;

  /// Initializes the underlying [FlagSource] and emits a change notification.
  ///
  /// Errors are caught and forwarded to [onError] so startup is never broken.
  Future<void> init() async {
    try {
      await _source.init();
      if (!_changes.isClosed) _changes.add(null);
    } catch (error, stackTrace) {
      _onError?.call('<init>', error, stackTrace);
    }
  }

  /// Refreshes the underlying [FlagSource] and emits a change notification.
  ///
  /// Errors are caught and forwarded to [onError].
  Future<void> refresh() async {
    try {
      await _source.refresh();
      if (!_changes.isClosed) _changes.add(null);
    } catch (error, stackTrace) {
      _onError?.call('<refresh>', error, stackTrace);
    }
  }

  /// Replaces the stored [FlagContext] and notifies [onChanges] listeners.
  void updateContext(FlagContext context) {
    _context = context;
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Evaluates [flag] and returns whether it is enabled.
  bool isEnabled(FeatureFlag flag, {FlagContext? context}) =>
      evaluate(flag, context: context).value;

  /// Evaluates a flag by [key] without declaring a [FeatureFlag] object.
  bool isEnabledKey(
    String key, {
    bool defaultValue = false,
    FlagContext? context,
  }) => evaluate(
    FeatureFlag(key: key, defaultValue: defaultValue),
    context: context,
  ).value;

  /// Evaluates [flag] and returns a [FlagEvaluation] describing both the
  /// boolean result and the reason behind it.
  FlagEvaluation evaluate(FeatureFlag flag, {FlagContext? context}) {
    final Object? raw;
    try {
      raw = _source.getRawValue(flag.key);
    } catch (error, stackTrace) {
      _onError?.call(flag.key, error, stackTrace);
      return FlagEvaluation(
        key: flag.key,
        value: flag.defaultValue,
        reason: FlagEvaluationReason.parseError,
        error: error,
      );
    }

    final ParsedFlagConfig? parsed;
    try {
      parsed = _parser.parse(raw);
    } catch (error, stackTrace) {
      _onError?.call(flag.key, error, stackTrace);
      return FlagEvaluation(
        key: flag.key,
        value: flag.defaultValue,
        reason: FlagEvaluationReason.parseError,
        error: error,
      );
    }

    if (parsed == null) {
      return FlagEvaluation(
        key: flag.key,
        value: flag.defaultValue,
        reason: FlagEvaluationReason.fallbackDefault,
      );
    }

    switch (parsed) {
      case ScalarFlagConfig(:final value):
        return FlagEvaluation(
          key: flag.key,
          value: value,
          reason: FlagEvaluationReason.scalar,
        );
      case DisabledFlagConfig():
        return FlagEvaluation(
          key: flag.key,
          value: false,
          reason: FlagEvaluationReason.disabledInConfig,
        );
      case RuleFlagConfig(:final rule):
        try {
          final effectiveContext = context ?? this.context;
          final matched = rule.evaluate(effectiveContext, flagKey: flag.key);
          return FlagEvaluation(
            key: flag.key,
            value: matched,
            reason: matched
                ? FlagEvaluationReason.ruleMatched
                : FlagEvaluationReason.ruleNotMatched,
          );
        } catch (error, stackTrace) {
          _onError?.call(flag.key, error, stackTrace);
          return FlagEvaluation(
            key: flag.key,
            value: flag.defaultValue,
            reason: FlagEvaluationReason.parseError,
            error: error,
          );
        }
    }
  }

  /// Releases the internal stream controller and source subscription.
  Future<void> dispose() async {
    await _sourceSubscription?.cancel();
    await _changes.close();
  }
}
