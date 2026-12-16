/// Parsed application version in `x.y.z` form with an optional `+build`
/// suffix (e.g. `'1.3.0'` or `'1.3.0+20'`).
class FlagVersion implements Comparable<FlagVersion> {
  /// Creates a [FlagVersion] from numeric [segments] and an optional [build].
  const FlagVersion(this.segments, [this.build]);

  /// Numeric version segments, most significant first (`'1.3.0'` → `[1, 3, 0]`).
  final List<int> segments;

  /// Optional build number parsed from a `+build` suffix.
  final int? build;

  /// Parses [raw] into a [FlagVersion], or returns `null` if [raw] is empty or
  /// malformed.
  static FlagVersion? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final plusIndex = trimmed.indexOf('+');
    final versionPart = plusIndex == -1
        ? trimmed
        : trimmed.substring(0, plusIndex);
    final buildPart = plusIndex == -1 ? null : trimmed.substring(plusIndex + 1);

    final parts = versionPart.split('.');
    final segments = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part.trim());
      if (value == null || value < 0) return null;
      segments.add(value);
    }
    if (segments.isEmpty) return null;

    int? build;
    if (buildPart != null) {
      build = int.tryParse(buildPart.trim());
      if (build == null || build < 0) return null;
    }

    return FlagVersion(List<int>.unmodifiable(segments), build);
  }

  /// Compares [segments] left-to-right (missing trailing segments count as `0`,
  /// so `'1.2'` equals `'1.2.0'`).
  ///
  /// When segments tie, [build] breaks the tie only if both versions carry a
  /// build number.
  @override
  int compareTo(FlagVersion other) {
    final maxLength = segments.length > other.segments.length
        ? segments.length
        : other.segments.length;
    for (var i = 0; i < maxLength; i++) {
      final mine = i < segments.length ? segments[i] : 0;
      final theirs = i < other.segments.length ? other.segments[i] : 0;
      if (mine != theirs) return mine.compareTo(theirs);
    }

    final myBuild = build;
    final otherBuild = other.build;
    if (myBuild == null || otherBuild == null) return 0;
    return myBuild.compareTo(otherBuild);
  }

  /// Whether this version is strictly lower than [other].
  bool operator <(FlagVersion other) => compareTo(other) < 0;

  /// Whether this version is lower than or equal to [other].
  bool operator <=(FlagVersion other) => compareTo(other) <= 0;

  /// Whether this version is strictly higher than [other].
  bool operator >(FlagVersion other) => compareTo(other) > 0;

  /// Whether this version is higher than or equal to [other].
  bool operator >=(FlagVersion other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is FlagVersion && compareTo(other) == 0;

  @override
  int get hashCode {
    var normalizedLength = segments.length;
    while (normalizedLength > 1 && segments[normalizedLength - 1] == 0) {
      normalizedLength--;
    }
    return Object.hashAll(segments.take(normalizedLength));
  }

  @override
  String toString() => segments.join('.') + (build == null ? '' : '+$build');
}
