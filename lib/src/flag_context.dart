/// Immutable evaluation context passed to feature flag rules.
///
/// Every input — including the current timestamp [now] — is injected so
/// evaluations stay deterministic and easy to test without relying on
/// `DateTime.now()` internally.
class FlagContext {
  /// Creates an evaluation context.
  const FlagContext({
    this.userId,
    this.appVersion,
    this.buildNumber,
    this.flavor,
    this.platform,
    this.now,
    this.attributes = const <String, Object?>{},
  });

  /// Identifier of the current user (used by [UserIdsRule] and [PercentRule]).
  final String? userId;

  /// Installed application version in `x.y.z` or `x.y.z+build` format
  /// (used by [VersionRule] and [UpdatePolicy]).
  final String? appVersion;

  /// Installed application build number. When omitted, [VersionRule] falls
  /// back to the `+build` suffix of [appVersion] if present.
  final int? buildNumber;

  /// Running application flavor or environment (e.g. `'dev'`, `'staging'`,
  /// `'prod'`). Used by [FlavorRule].
  final String? flavor;

  /// Running platform key (e.g. `'android'`, `'ios'`). Used by
  /// [PlatformRule].
  ///
  /// Injected by the application like every other input: this package is
  /// pure Dart and never probes the host itself. The conventional values
  /// are the lowercase system names (`'android'`, `'ios'`, `'macos'`,
  /// `'windows'`, `'linux'`, `'web'`), so the same console value means the
  /// same thing across every consumer app. A browser should report `'web'`
  /// rather than the system it runs on: a mobile browser otherwise looks
  /// like a native store platform.
  final String? platform;

  /// Evaluation timestamp used by [DateRangeRule].
  ///
  /// Injected by the caller rather than calling `DateTime.now()` internally
  /// so rule evaluation remains deterministic in tests.
  final DateTime? now;

  /// Extensible application-specific attributes (e.g. `auth_mode`, family
  /// role, plan tier). Used by [AttributeRule] and custom [FlagRule]s.
  final Map<String, Object?> attributes;

  /// Convenience accessor for [attributes].
  Object? operator [](String key) => attributes[key];

  /// Returns a copy of this context with the given fields replaced.
  ///
  /// Pass `mergeAttributes: true` to merge [attributes] into the existing map
  /// instead of replacing it.
  FlagContext copyWith({
    String? userId,
    String? appVersion,
    int? buildNumber,
    String? flavor,
    String? platform,
    DateTime? now,
    Map<String, Object?>? attributes,
    bool mergeAttributes = false,
  }) {
    final nextAttributes = attributes == null
        ? this.attributes
        : mergeAttributes
        ? <String, Object?>{...this.attributes, ...attributes}
        : Map<String, Object?>.unmodifiable(attributes);

    return FlagContext(
      userId: userId ?? this.userId,
      appVersion: appVersion ?? this.appVersion,
      buildNumber: buildNumber ?? this.buildNumber,
      flavor: flavor ?? this.flavor,
      platform: platform ?? this.platform,
      now: now ?? this.now,
      attributes: nextAttributes,
    );
  }
}
