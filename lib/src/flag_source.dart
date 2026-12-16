import 'dart:async';

/// Backend-agnostic source of raw feature flag values.
///
/// Typical production implementation: a thin adapter around Firebase Remote
/// Config (kept in the consuming app so this package stays free of Firebase
/// and platform plugin dependencies).
///
/// Built-in implementations:
/// - [StaticFlagSource] — in-memory constant values (tests, offline mode)
/// - [OverrideFlagSource] — mutable runtime overrides (dev / QA screens)
/// - [CompositeFlagSource] — priority chain across multiple sources
abstract interface class FlagSource {
  /// Initializes the source (e.g. applies defaults and performs initial fetch).
  Future<void> init();

  /// Refreshes values from the backing store within its throttling rules.
  Future<void> refresh();

  /// Returns the raw value for [key] (`bool`, `String`, or `Map<String, Object?>`),
  /// or `null` when [key] is not present in this source.
  Object? getRawValue(String key);

  /// Emits whenever values in this source may have changed (e.g. real-time
  /// Remote Config updates or dev overrides).
  Stream<void> get onChanges;
}

/// Immutable in-memory [FlagSource] for unit tests, offline mode, and
/// compiled-in configurations.
final class StaticFlagSource implements FlagSource {
  /// Creates a static source serving [values].
  const StaticFlagSource(this.values);

  /// Static raw flag values keyed by flag key (e.g. `'ff_quests'`).
  final Map<String, Object?> values;

  @override
  Future<void> init() async {}

  @override
  Future<void> refresh() async {}

  @override
  Object? getRawValue(String key) => values[key];

  @override
  Stream<void> get onChanges => const Stream<void>.empty();
}

/// Mutable [FlagSource] for development and QA overrides.
///
/// Optionally wraps a [fallback] source (such as Remote Config): any key set
/// via [setOverride] takes precedence over [fallback], while unset keys fall
/// through to [fallback].
final class OverrideFlagSource implements FlagSource {
  /// Creates an override source with optional [initialOverrides] and
  /// [fallback] source.
  OverrideFlagSource({Map<String, Object?>? initialOverrides, this._fallback})
    : _overrides = <String, Object?>{...?initialOverrides} {
    _fallbackSubscription = _fallback?.onChanges.listen((_) {
      if (!_changes.isClosed) _changes.add(null);
    });
  }

  final FlagSource? _fallback;
  final Map<String, Object?> _overrides;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  StreamSubscription<void>? _fallbackSubscription;

  /// Unmodifiable view of the currently active overrides.
  Map<String, Object?> get overrides =>
      Map<String, Object?>.unmodifiable(_overrides);

  /// Whether [key] currently has an active override.
  bool hasOverride(String key) => _overrides.containsKey(key);

  /// Sets or replaces the override for [key] and notifies listeners.
  void setOverride(String key, Object? value) {
    _overrides[key] = value;
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Removes the override for [key] (falling back to [fallback]) and notifies
  /// listeners if an override was present.
  void removeOverride(String key) {
    if (_overrides.containsKey(key)) {
      _overrides.remove(key);
      if (!_changes.isClosed) _changes.add(null);
    }
  }

  /// Clears all active overrides and notifies listeners if any were present.
  void clearOverrides() {
    if (_overrides.isNotEmpty) {
      _overrides.clear();
      if (!_changes.isClosed) _changes.add(null);
    }
  }

  @override
  Future<void> init() async {
    await _fallback?.init();
  }

  @override
  Future<void> refresh() async {
    await _fallback?.refresh();
  }

  @override
  Object? getRawValue(String key) {
    if (_overrides.containsKey(key)) return _overrides[key];
    return _fallback?.getRawValue(key);
  }

  @override
  Stream<void> get onChanges => _changes.stream;

  /// Releases the internal stream controller and fallback subscription.
  Future<void> dispose() async {
    await _fallbackSubscription?.cancel();
    await _changes.close();
  }
}

/// Priority chain of [FlagSource]s where the first source returning a non-null
/// value wins.
final class CompositeFlagSource implements FlagSource {
  /// Creates a composite source ordered from highest to lowest priority.
  CompositeFlagSource(List<FlagSource> sources)
    : _sources = List<FlagSource>.unmodifiable(sources) {
    for (final source in _sources) {
      _subscriptions.add(
        source.onChanges.listen((_) {
          if (!_changes.isClosed) _changes.add(null);
        }),
      );
    }
  }

  final List<FlagSource> _sources;
  final List<StreamSubscription<void>> _subscriptions =
      <StreamSubscription<void>>[];
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Sources in priority order (highest first).
  List<FlagSource> get sources => _sources;

  @override
  Future<void> init() async {
    for (final source in _sources) {
      await source.init();
    }
  }

  @override
  Future<void> refresh() async {
    for (final source in _sources) {
      await source.refresh();
    }
  }

  @override
  Object? getRawValue(String key) {
    for (final source in _sources) {
      final value = source.getRawValue(key);
      if (value != null) return value;
    }
    return null;
  }

  @override
  Stream<void> get onChanges => _changes.stream;

  /// Releases stream subscriptions and the internal controller.
  Future<void> dispose() async {
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    await _changes.close();
  }
}
