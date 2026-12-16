import 'dart:convert';

import 'flag_context.dart';
import 'flag_rule.dart';
import 'flag_version.dart';

/// Outcome of evaluating an [UpdatePolicy] against a [FlagContext].
enum UpdateRequirement {
  /// The installed version meets all floors (or could not be parsed safely).
  none,

  /// The installed version is below [UpdatePolicy.minRecommended].
  recommended,

  /// The installed version is below [UpdatePolicy.minRequired].
  required,
}

/// Version-floor policy reusing [VersionRule] and [FlagContext].
///
/// Mirrors the JSON format stored in Remote Config:
/// `{"minRequired": "1.2.0", "minRecommended": "1.3.0"}`.
///
/// An unreadable or missing version never blocks the user — [evaluate]
/// returns [UpdateRequirement.none] whenever the installed version or a floor
/// cannot be parsed.
class UpdatePolicy {
  /// Creates an [UpdatePolicy] with optional [minRequired] and
  /// [minRecommended] floors.
  const UpdatePolicy({this.minRequired, this.minRecommended});

  /// Version floor below which an update is mandatory (e.g. `'1.2.0'`).
  final String? minRequired;

  /// Version floor below which an update is recommended (e.g. `'1.3.0'`).
  final String? minRecommended;

  /// Parses an [UpdatePolicy] from a decoded JSON map.
  factory UpdatePolicy.fromJson(Map<String, Object?> json) {
    final rawRequired = json['minRequired'];
    final rawRecommended = json['minRecommended'];
    return UpdatePolicy(
      minRequired: rawRequired is String && rawRequired.trim().isNotEmpty
          ? rawRequired.trim()
          : null,
      minRecommended:
          rawRecommended is String && rawRecommended.trim().isNotEmpty
          ? rawRecommended.trim()
          : null,
    );
  }

  /// Parses [raw] (a JSON string or decoded `Map`) into an [UpdatePolicy], or
  /// returns `null` when [raw] is absent or malformed.
  static UpdatePolicy? tryParse(Object? raw) {
    if (raw == null) return null;
    if (raw is Map) {
      final map = <String, Object?>{};
      for (final entry in raw.entries) {
        if (entry.key is! String) return null;
        map[entry.key as String] = entry.value;
      }
      return UpdatePolicy.fromJson(map);
    }
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) return tryParse(decoded);
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  /// Evaluates this policy against [context] using [VersionRule].
  UpdateRequirement evaluate(FlagContext context) {
    final rawCurrent = context.appVersion;
    if (rawCurrent == null || FlagVersion.tryParse(rawCurrent) == null) {
      return UpdateRequirement.none;
    }

    if (minRequired != null && FlagVersion.tryParse(minRequired!) != null) {
      if (!VersionRule(minVersion: minRequired).evaluate(context)) {
        return UpdateRequirement.required;
      }
    }

    if (minRecommended != null &&
        FlagVersion.tryParse(minRecommended!) != null) {
      if (!VersionRule(minVersion: minRecommended).evaluate(context)) {
        return UpdateRequirement.recommended;
      }
    }

    return UpdateRequirement.none;
  }
}
