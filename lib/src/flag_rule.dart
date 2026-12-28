import 'flag_context.dart';
import 'flag_version.dart';

/// Base contract for a feature flag rule evaluated against a [FlagContext].
abstract class FlagRule {
  /// Const constructor for subclasses.
  const FlagRule();

  /// Evaluates this rule against [context].
  ///
  /// [flagKey] is forwarded by [FeatureFlagService] so rules such as
  /// [PercentRule] can salt deterministic bucketing per flag.
  bool evaluate(FlagContext context, {String flagKey = ''});
}

/// Rule that always returns a constant boolean [value].
class ConstantRule extends FlagRule {
  /// Creates a rule that always evaluates to [value].
  const ConstantRule(this.value);

  /// Constant result returned by [evaluate].
  final bool value;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) => value;
}

/// Enables a flag only for explicit user IDs.
///
/// JSON representation: `{"onlyFor": ["uid1", "uid2"]}`.
class UserIdsRule extends FlagRule {
  /// Creates a rule matching any user whose [FlagContext.userId] is in
  /// [userIds].
  const UserIdsRule(this.userIds);

  /// Allowed user IDs.
  final Set<String> userIds;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) {
    final userId = context.userId;
    if (userId == null || userId.isEmpty) return false;
    return userIds.contains(userId);
  }
}

/// Enables a flag within an inclusive UTC date/time window.
///
/// JSON representation: `{"from": "2026-11-01T00:00:00Z", "until": "2026-12-01T00:00:00Z"}`
/// (either bound may be omitted).
///
/// Relies strictly on [FlagContext.now] and never calls `DateTime.now()`
/// internally; returns `false` when [FlagContext.now] is `null`.
class DateRangeRule extends FlagRule {
  /// Creates a date-range rule with optional inclusive [from] and [until]
  /// bounds.
  const DateRangeRule({this.from, this.until});

  /// Inclusive lower bound (compared in UTC).
  final DateTime? from;

  /// Inclusive upper bound (compared in UTC).
  final DateTime? until;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) {
    final now = context.now;
    if (now == null) return false;

    final utcNow = now.toUtc();
    final lower = from?.toUtc();
    final upper = until?.toUtc();

    if (lower != null && upper != null && lower.isAfter(upper)) return false;
    if (lower != null && utcNow.isBefore(lower)) return false;
    if (upper != null && utcNow.isAfter(upper)) return false;
    return true;
  }
}

/// Enables a flag based on the installed app version and/or build number.
///
/// JSON representation: `{"minVersion": "1.3.0", "minBuild": 20}` (optional
/// `maxVersion` and `maxBuild` bounds are also supported).
class VersionRule extends FlagRule {
  /// Creates a version constraint rule.
  const VersionRule({
    this.minVersion,
    this.minBuild,
    this.maxVersion,
    this.maxBuild,
  });

  /// Inclusive minimum version string (e.g. `'1.3.0'` or `'1.3.0+20'`).
  final String? minVersion;

  /// Inclusive minimum build number.
  final int? minBuild;

  /// Inclusive maximum version string.
  final String? maxVersion;

  /// Inclusive maximum build number.
  final int? maxBuild;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) {
    final parsedCurrent = context.appVersion == null
        ? null
        : FlagVersion.tryParse(context.appVersion!);
    final effectiveCurrent =
        parsedCurrent != null &&
            parsedCurrent.build == null &&
            context.buildNumber != null
        ? FlagVersion(parsedCurrent.segments, context.buildNumber)
        : parsedCurrent;

    if (minVersion != null) {
      final min = FlagVersion.tryParse(minVersion!);
      if (min == null || effectiveCurrent == null) return false;
      if (effectiveCurrent < min) return false;
    }

    if (maxVersion != null) {
      final max = FlagVersion.tryParse(maxVersion!);
      if (max == null || effectiveCurrent == null) return false;
      if (effectiveCurrent > max) return false;
    }

    if (minBuild != null || maxBuild != null) {
      final effectiveBuild = context.buildNumber ?? parsedCurrent?.build;
      if (effectiveBuild == null) return false;
      if (minBuild != null && effectiveBuild < minBuild!) return false;
      if (maxBuild != null && effectiveBuild > maxBuild!) return false;
    }

    return true;
  }
}

/// Enables a flag only on specific application flavors.
///
/// Matching is case-insensitive (`'Dev'` matches `'dev'`).
///
/// JSON representation: `{"flavors": ["dev", "staging"]}`.
class FlavorRule extends FlagRule {
  /// Creates a rule matching any flavor in [flavors].
  const FlavorRule(this.flavors);

  /// Allowed flavors.
  final Set<String> flavors;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) {
    final flavor = context.flavor?.trim();
    if (flavor == null || flavor.isEmpty) return false;
    final normalized = flavor.toLowerCase();
    for (final candidate in flavors) {
      if (candidate.trim().toLowerCase() == normalized) return true;
    }
    return false;
  }
}

/// Enables a flag only on specific platforms.
///
/// Matching is case-insensitive (`'Android'` matches `'android'`).
///
/// JSON representation: `{"platforms": ["android", "ios"]}`.
///
/// The platform is whatever the application injected in
/// [FlagContext.platform]; the conventional values are the lowercase system
/// names (`'android'`, `'ios'`, `'web'`, ...).
class PlatformRule extends FlagRule {
  /// Creates a rule matching any platform in [platforms].
  const PlatformRule(this.platforms);

  /// Allowed platforms.
  final Set<String> platforms;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) {
    final platform = context.platform?.trim();
    if (platform == null || platform.isEmpty) return false;
    final normalized = platform.toLowerCase();
    for (final candidate in platforms) {
      if (candidate.trim().toLowerCase() == normalized) return true;
    }
    return false;
  }
}

/// Enables a flag for a deterministic percentage of users by hashing
/// `userId` (salted with [salt] or the evaluated `flagKey`).
///
/// JSON representation: `{"percent": 25}` (optional `"salt": "v2"`).
///
/// Bucketing is monotonic: raising [percent] from `10` to `25` keeps every
/// user who was already in the `10%` cohort. Uses 32-bit FNV-1a hashing so
/// buckets are identical across Dart VM and Web.
class PercentRule extends FlagRule {
  /// Creates a percentage rollout rule where [percent] is in `[0, 100]`.
  const PercentRule(this.percent, {this.salt});

  /// Target rollout percentage (`0` = nobody, `100` = everyone).
  final num percent;

  /// Optional custom salt overriding `flagKey` for bucket computation.
  final String? salt;

  /// Computes a deterministic bucket in `[0.0, 100.0)` for [userId] and [salt].
  static double bucketFor(String userId, {String salt = ''}) {
    final input = '$salt:$userId';
    // 32-bit FNV-1a hash using shift-add so intermediate values never exceed
    // JS's 53-bit safe integer limit (identical on Dart VM and Web).
    var hash = 0x811c9dc5;
    for (var i = 0; i < input.length; i++) {
      hash ^= input.codeUnitAt(i);
      hash =
          (hash +
              ((hash << 1) & 0xffffffff) +
              ((hash << 4) & 0xffffffff) +
              ((hash << 7) & 0xffffffff) +
              ((hash << 8) & 0xffffffff) +
              ((hash << 24) & 0xffffffff)) &
          0xffffffff;
    }
    return (hash % 10000) / 100.0;
  }

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) {
    if (percent <= 0) return false;
    if (percent >= 100) return true;

    final userId = context.userId;
    if (userId == null || userId.isEmpty) return false;

    final bucket = bucketFor(userId, salt: salt ?? flagKey);
    return bucket < percent;
  }
}

/// Enables a flag when custom [FlagContext.attributes] match expected values.
///
/// JSON representation:
/// `{"attributes": {"auth_mode": "online", "role": ["parent", "admin"]}}`.
///
/// A list expected value acts as an "is any of" check; any other value is
/// compared with `==`. Every entry in [expected] must match.
class AttributeRule extends FlagRule {
  /// Creates a rule matching [expected] attribute values.
  const AttributeRule(this.expected);

  /// Map of attribute name to expected value (or list of allowed values).
  final Map<String, Object?> expected;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) {
    for (final entry in expected.entries) {
      if (!context.attributes.containsKey(entry.key)) return false;
      final actual = context.attributes[entry.key];
      final target = entry.value;
      if (target is List) {
        if (!target.contains(actual)) return false;
      } else if (actual != target) {
        return false;
      }
    }
    return true;
  }
}

/// Logical AND combinator: evaluates to `true` only if every rule in [rules]
/// evaluates to `true`.
///
/// JSON representation: `{"all": [<rule>, ...]}`.
class AllRule extends FlagRule {
  /// Creates an AND combinator over [rules].
  const AllRule(this.rules);

  /// Child rules that must all match.
  final List<FlagRule> rules;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) {
    for (final rule in rules) {
      if (!rule.evaluate(context, flagKey: flagKey)) return false;
    }
    return true;
  }
}

/// Logical OR combinator: evaluates to `true` if at least one rule in [rules]
/// evaluates to `true`.
///
/// JSON representation: `{"any": [<rule>, ...]}`.
class AnyRule extends FlagRule {
  /// Creates an OR combinator over [rules].
  const AnyRule(this.rules);

  /// Child rules of which at least one must match.
  final List<FlagRule> rules;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) {
    for (final rule in rules) {
      if (rule.evaluate(context, flagKey: flagKey)) return true;
    }
    return false;
  }
}

/// Logical NOT combinator: inverts the result of [rule].
///
/// JSON representation: `{"not": <rule>}`.
class NotRule extends FlagRule {
  /// Creates a negation combinator around [rule].
  const NotRule(this.rule);

  /// Child rule whose result is inverted.
  final FlagRule rule;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) =>
      !rule.evaluate(context, flagKey: flagKey);
}
