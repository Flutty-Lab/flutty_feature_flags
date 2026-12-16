/// Descriptor for a boolean feature flag declared in an app's flag catalog.
///
/// Keys conventionally use the `ff_` prefix (e.g. `'ff_quests'`) so feature
/// flags coexist cleanly with other Remote Config parameters.
class FeatureFlag {
  /// Creates a feature flag descriptor.
  const FeatureFlag({
    required this.key,
    this.defaultValue = false,
    this.description,
  });

  /// Parameter key in the [FlagSource] (conventionally prefixed with `ff_`).
  final String key;

  /// Safe local fallback used before the first remote fetch, when the key is
  /// absent, or when the remote value cannot be parsed.
  final bool defaultValue;

  /// Optional human-readable description (useful for debug/override menus).
  final String? description;
}

/// Explains why [FeatureFlagService.evaluate] produced its result.
enum FlagEvaluationReason {
  /// Value came from a direct boolean scalar (`true` / `false`).
  scalar,

  /// JSON config explicitly set `"enabled": false`.
  disabledInConfig,

  /// JSON rule tree evaluated to `true`.
  ruleMatched,

  /// JSON rule tree evaluated to `false`.
  ruleNotMatched,

  /// Flag key was absent or empty in the source; [FeatureFlag.defaultValue]
  /// was returned.
  fallbackDefault,

  /// Raw value could not be parsed or rule evaluation threw;
  /// [FeatureFlag.defaultValue] was returned safely.
  parseError,
}

/// Detailed result returned by [FeatureFlagService.evaluate].
class FlagEvaluation {
  /// Creates a [FlagEvaluation].
  const FlagEvaluation({
    required this.key,
    required this.value,
    required this.reason,
    this.error,
  });

  /// Key of the evaluated flag.
  final String key;

  /// Resulting boolean decision.
  final bool value;

  /// Why [value] was chosen.
  final FlagEvaluationReason reason;

  /// Parse or evaluation error when [reason] is [FlagEvaluationReason.parseError].
  final Object? error;
}
