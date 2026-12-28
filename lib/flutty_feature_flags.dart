/// Client-side feature flags for Flutter and Dart.
///
/// Provides an injectable [FlagContext], a composable rule engine
/// ([UserIdsRule], [DateRangeRule], [VersionRule], [FlavorRule],
/// [PlatformRule], [PercentRule], [AttributeRule], and combinators [AllRule],
/// [AnyRule], [NotRule]), a JSON rule parser ([FlagRuleParser]), pluggable
/// value sources
/// ([FlagSource], [StaticFlagSource], [OverrideFlagSource],
/// [CompositeFlagSource]), a reactive evaluator ([FeatureFlagService]), and
/// [UpdatePolicy] for version-based update checks.
library;

export 'src/feature_flag.dart';
export 'src/feature_flag_service.dart';
export 'src/flag_context.dart';
export 'src/flag_rule.dart';
export 'src/flag_rule_parser.dart';
export 'src/flag_source.dart';
export 'src/flag_version.dart';
export 'src/update_policy.dart';
