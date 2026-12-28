import 'dart:convert';

import 'flag_rule.dart';
import 'flag_version.dart';

/// Custom parser callback for extending [FlagRuleParser] with app-specific
/// JSON rule keys.
///
/// Receives the raw value associated with a registered key and returns a
/// [FlagRule], or throws a [FormatException] when invalid.
typedef CustomRuleParser = FlagRule Function(Object? value);

/// Result of parsing a raw flag value from a [FlagSource].
sealed class ParsedFlagConfig {
  /// Const constructor for subclasses.
  const ParsedFlagConfig();
}

/// Flag configured as a direct boolean scalar (`true` / `false`).
final class ScalarFlagConfig extends ParsedFlagConfig {
  /// Creates a scalar flag configuration.
  const ScalarFlagConfig(this.value);

  /// Parsed scalar boolean value.
  final bool value;
}

/// Flag configured as a JSON rule object with `"enabled": false`.
final class DisabledFlagConfig extends ParsedFlagConfig {
  /// Creates a disabled flag configuration.
  const DisabledFlagConfig();
}

/// Flag configured with a client-side [FlagRule] tree.
final class RuleFlagConfig extends ParsedFlagConfig {
  /// Creates a rule-backed flag configuration.
  const RuleFlagConfig(this.rule);

  /// Root rule to evaluate against a [FlagContext].
  final FlagRule rule;
}

/// Parses scalar and JSON flag values into [ParsedFlagConfig] and [FlagRule]
/// trees.
///
/// Supported raw inputs:
/// - `bool` (`true` / `false`)
/// - `String`: `'true'`, `'false'` (case-insensitive), or a JSON object string
/// - `Map<String, Object?>`: already-decoded JSON object
///
/// Supported JSON rule keys:
/// - `enabled` (`bool`): optional kill-switch; when `false`, disables the flag
///   immediately regardless of other keys.
/// - `onlyFor` (`List<String>`) → [UserIdsRule]
/// - `from` / `until` (ISO-8601 `String`) → [DateRangeRule]
/// - `minVersion` / `maxVersion` (`String`), `minBuild` / `maxBuild` (`int`) → [VersionRule]
/// - `flavors` (`List<String>`) → [FlavorRule]
/// - `platforms` (`List<String>`) → [PlatformRule]
/// - `percent` (`num`), optional `salt` (`String`) → [PercentRule]
/// - `attributes` (`Map<String, Object?>`) → [AttributeRule]
/// - `all` (`List<Map>`) → [AllRule]
/// - `any` (`List<Map>`) → [AnyRule]
/// - `not` (`Map`) → [NotRule]
class FlagRuleParser {
  /// Creates a [FlagRuleParser] with optional [customParsers] keyed by JSON
  /// field name.
  const FlagRuleParser({
    this.customParsers = const <String, CustomRuleParser>{},
  });

  /// Optional custom rule parsers keyed by JSON property name.
  final Map<String, CustomRuleParser> customParsers;

  /// Parses [raw] into a [ParsedFlagConfig], or returns `null` when [raw] is
  /// `null` or an empty/whitespace-only string (meaning "not configured").
  ///
  /// Throws a [FormatException] when [raw] is present but malformed.
  ParsedFlagConfig? parse(Object? raw) {
    if (raw == null) return null;

    if (raw is bool) {
      return ScalarFlagConfig(raw);
    }

    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;

      final lower = trimmed.toLowerCase();
      if (lower == 'true') return const ScalarFlagConfig(true);
      if (lower == 'false') return const ScalarFlagConfig(false);

      final Object? decoded;
      try {
        decoded = jsonDecode(trimmed);
      } on FormatException {
        throw FormatException('Invalid feature flag value: "$trimmed"');
      }

      if (decoded is bool) return ScalarFlagConfig(decoded);
      if (decoded is Map) {
        return _parseConfigMap(_asStringKeyMap(decoded));
      }
      throw FormatException(
        'Expected boolean or JSON object for feature flag, got ${decoded.runtimeType}',
      );
    }

    if (raw is Map) {
      return _parseConfigMap(_asStringKeyMap(raw));
    }

    throw FormatException(
      'Unsupported feature flag value type: ${raw.runtimeType}',
    );
  }

  /// Parses a JSON rule object [json] into a [FlagRule].
  ///
  /// Throws a [FormatException] when the object is empty or contains invalid
  /// rule definitions.
  FlagRule parseRule(Map<String, Object?> json) {
    final rules = _extractRules(json, allowEnabledKey: false);
    if (rules.isEmpty) {
      throw const FormatException('Rule object contains no recognized rules');
    }
    return rules.length == 1 ? rules.first : AllRule(rules);
  }

  ParsedFlagConfig _parseConfigMap(Map<String, Object?> json) {
    bool? enabled;
    if (json.containsKey('enabled')) {
      final rawEnabled = json['enabled'];
      if (rawEnabled is! bool) {
        throw FormatException(
          '"enabled" must be a bool, got ${rawEnabled.runtimeType}',
        );
      }
      enabled = rawEnabled;
    }

    if (enabled == false) {
      return const DisabledFlagConfig();
    }

    final rules = _extractRules(json, allowEnabledKey: true);
    if (rules.isEmpty) {
      if (enabled == true) {
        return const ScalarFlagConfig(true);
      }
      throw const FormatException(
        'Flag JSON object must specify "enabled" or at least one rule',
      );
    }

    final rootRule = rules.length == 1 ? rules.first : AllRule(rules);
    return RuleFlagConfig(rootRule);
  }

  List<FlagRule> _extractRules(
    Map<String, Object?> json, {
    required bool allowEnabledKey,
  }) {
    final rules = <FlagRule>[];
    final consumedKeys = <String>{};

    if (allowEnabledKey && json.containsKey('enabled')) {
      consumedKeys.add('enabled');
    }

    if (json.containsKey('onlyFor')) {
      consumedKeys.add('onlyFor');
      rules.add(UserIdsRule(_readStringSet(json['onlyFor'], 'onlyFor')));
    }

    if (json.containsKey('from') || json.containsKey('until')) {
      DateTime? from;
      DateTime? until;
      if (json.containsKey('from')) {
        consumedKeys.add('from');
        from = _readDateTime(json['from'], 'from');
      }
      if (json.containsKey('until')) {
        consumedKeys.add('until');
        until = _readDateTime(json['until'], 'until');
      }
      rules.add(DateRangeRule(from: from, until: until));
    }

    if (json.containsKey('minVersion') ||
        json.containsKey('maxVersion') ||
        json.containsKey('minBuild') ||
        json.containsKey('maxBuild')) {
      String? minVersion;
      String? maxVersion;
      int? minBuild;
      int? maxBuild;

      if (json.containsKey('minVersion')) {
        consumedKeys.add('minVersion');
        minVersion = _readVersionString(json['minVersion'], 'minVersion');
      }
      if (json.containsKey('maxVersion')) {
        consumedKeys.add('maxVersion');
        maxVersion = _readVersionString(json['maxVersion'], 'maxVersion');
      }
      if (json.containsKey('minBuild')) {
        consumedKeys.add('minBuild');
        minBuild = _readInt(json['minBuild'], 'minBuild');
      }
      if (json.containsKey('maxBuild')) {
        consumedKeys.add('maxBuild');
        maxBuild = _readInt(json['maxBuild'], 'maxBuild');
      }

      rules.add(
        VersionRule(
          minVersion: minVersion,
          maxVersion: maxVersion,
          minBuild: minBuild,
          maxBuild: maxBuild,
        ),
      );
    }

    if (json.containsKey('flavors')) {
      consumedKeys.add('flavors');
      rules.add(FlavorRule(_readStringSet(json['flavors'], 'flavors')));
    }

    if (json.containsKey('platforms')) {
      consumedKeys.add('platforms');
      rules.add(PlatformRule(_readStringSet(json['platforms'], 'platforms')));
    }

    if (json.containsKey('percent')) {
      consumedKeys.add('percent');
      final rawPercent = json['percent'];
      if (rawPercent is! num ||
          !rawPercent.isFinite ||
          rawPercent < 0 ||
          rawPercent > 100) {
        throw FormatException(
          '"percent" must be a finite number between 0 and 100, got $rawPercent',
        );
      }
      String? salt;
      if (json.containsKey('salt')) {
        consumedKeys.add('salt');
        final rawSalt = json['salt'];
        if (rawSalt is! String) {
          throw FormatException(
            '"salt" must be a String, got ${rawSalt.runtimeType}',
          );
        }
        salt = rawSalt;
      }
      rules.add(PercentRule(rawPercent, salt: salt));
    } else if (json.containsKey('salt')) {
      throw const FormatException('"salt" requires "percent"');
    }

    if (json.containsKey('attributes')) {
      consumedKeys.add('attributes');
      final rawAttributes = json['attributes'];
      if (rawAttributes is! Map) {
        throw FormatException(
          '"attributes" must be a JSON object, got ${rawAttributes.runtimeType}',
        );
      }
      rules.add(AttributeRule(_asStringKeyMap(rawAttributes)));
    }

    if (json.containsKey('all')) {
      consumedKeys.add('all');
      rules.add(AllRule(_readRuleList(json['all'], 'all')));
    }

    if (json.containsKey('any')) {
      consumedKeys.add('any');
      rules.add(AnyRule(_readRuleList(json['any'], 'any')));
    }

    if (json.containsKey('not')) {
      consumedKeys.add('not');
      final rawNot = json['not'];
      if (rawNot is! Map) {
        throw FormatException(
          '"not" must be a JSON rule object, got ${rawNot.runtimeType}',
        );
      }
      rules.add(NotRule(parseRule(_asStringKeyMap(rawNot))));
    }

    for (final entry in customParsers.entries) {
      if (json.containsKey(entry.key)) {
        consumedKeys.add(entry.key);
        rules.add(entry.value(json[entry.key]));
      }
    }

    final unknownKeys = json.keys
        .where((key) => !consumedKeys.contains(key))
        .toList();
    if (unknownKeys.isNotEmpty) {
      throw FormatException(
        'Unknown feature flag rule key(s): ${unknownKeys.join(', ')}',
      );
    }

    return rules;
  }

  Map<String, Object?> _asStringKeyMap(Map<Object?, Object?> raw) {
    final result = <String, Object?>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) {
        throw FormatException(
          'JSON object keys must be strings, got ${key.runtimeType}',
        );
      }
      result[key] = entry.value;
    }
    return result;
  }

  Set<String> _readStringSet(Object? raw, String field) {
    if (raw is! List) {
      throw FormatException(
        '"$field" must be a list of strings, got ${raw.runtimeType}',
      );
    }
    final result = <String>{};
    for (final item in raw) {
      if (item is! String) {
        throw FormatException(
          '"$field" elements must be strings, got ${item.runtimeType}',
        );
      }
      result.add(item);
    }
    return Set<String>.unmodifiable(result);
  }

  static final RegExp _isoDatePrefix = RegExp(
    r'^([+-]?\d{4,6})-?(\d{2})-?(\d{2})',
  );

  DateTime _readDateTime(Object? raw, String field) {
    if (raw is! String) {
      throw FormatException(
        '"$field" must be an ISO-8601 date string, got ${raw.runtimeType}',
      );
    }
    final trimmed = raw.trim();
    final parsed = DateTime.tryParse(trimmed);
    if (parsed == null) {
      throw FormatException('Invalid ISO-8601 date for "$field": "$raw"');
    }
    final match = _isoDatePrefix.firstMatch(trimmed);
    if (match != null) {
      final year = int.parse(match.group(1)!);
      final month = int.parse(match.group(2)!);
      final day = int.parse(match.group(3)!);
      final check = DateTime.utc(year, month, day);
      if (check.year != year || check.month != month || check.day != day) {
        throw FormatException('Invalid calendar date for "$field": "$raw"');
      }
    }
    return parsed;
  }

  String _readVersionString(Object? raw, String field) {
    if (raw is! String || FlagVersion.tryParse(raw) == null) {
      throw FormatException('Invalid version string for "$field": "$raw"');
    }
    return raw.trim();
  }

  int _readInt(Object? raw, String field) {
    if (raw is! int || raw < 0) {
      throw FormatException(
        '"$field" must be a non-negative integer, got $raw',
      );
    }
    return raw;
  }

  List<FlagRule> _readRuleList(Object? raw, String field) {
    if (raw is! List) {
      throw FormatException(
        '"$field" must be a list of rule objects, got ${raw.runtimeType}',
      );
    }
    final rules = <FlagRule>[];
    for (final item in raw) {
      if (item is! Map) {
        throw FormatException(
          '"$field" elements must be JSON rule objects, got ${item.runtimeType}',
        );
      }
      rules.add(parseRule(_asStringKeyMap(item)));
    }
    return List<FlagRule>.unmodifiable(rules);
  }
}
