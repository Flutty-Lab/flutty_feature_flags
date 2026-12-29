# flutty_feature_flags

Client-side feature flags for Flutter and Dart:

- **Injectable `FlagContext`** — `userId`, `appVersion`, `buildNumber`,
  `flavor`, `platform`, `now` (never calls `DateTime.now()` internally), and
  extensible app-specific `attributes`.
- **Transparent Remote Config values** — each key holds either a scalar
  boolean (`ff_quests = true`) or a self-describing JSON rule object evaluated
  on the client, so the console always shows why a flag is on or off.
- **Pluggable `FlagSource`** — Firebase Remote Config stays in your app
  (zero Firebase or platform-plugin dependencies in this package); ships with
  `StaticFlagSource` (tests, offline), `OverrideFlagSource` (dev/QA menus),
  and `CompositeFlagSource`.
- **Safe by default** — missing, empty, or malformed remote values never
  throw and always fall back to the flag's local `defaultValue`.

## Declaring flags

Each app owns its catalog. Prefix keys with `ff_` so feature flags coexist
cleanly with other Remote Config parameters:

```dart
import 'package:flutty_feature_flags/flutty_feature_flags.dart';

abstract final class AppFlags {
  static const quests = FeatureFlag(
    key: 'ff_quests',
    defaultValue: false,
    description: 'Enable quests tab',
  );
}
```

## Setup

```dart
final flags = FeatureFlagService(
  source: OverrideFlagSource(fallback: myRemoteConfigFlagSource),
  contextProvider: () => FlagContext(
    userId: auth.currentUserId,
    appVersion: packageInfo.version,
    buildNumber: int.tryParse(packageInfo.buildNumber),
    flavor: appFlavor.name,
    // Lowercase system name, 'web' for any browser: a mobile browser must
    // not look like a native store platform. `TargetPlatform.name` is
    // camel-cased ('iOS', 'macOS'); `PlatformRule` ignores case, but keep
    // the lowercase convention so the value reads the same everywhere.
    platform: kIsWeb ? 'web' : defaultTargetPlatform.name.toLowerCase(),
    now: DateTime.now().toUtc(),
    attributes: {
      'auth_mode': auth.mode.name,
      'family_role': family.currentRole?.name,
    },
  ),
);

await flags.init();

if (flags.isEnabled(AppFlags.quests)) {
  // …
}
```

You can also manage the context imperatively with `initialContext` +
`flags.updateContext(...)` and subscribe to `flags.onChanges` to react to
context updates, dev overrides, or real-time Remote Config publishes.

Call `await flags.dispose()` when the service is no longer needed.

## Evaluating and debugging

```dart
flags.isEnabled(AppFlags.quests);                      // bool
flags.isEnabledKey('ff_quests', defaultValue: false);  // without a FeatureFlag

final evaluation = flags.evaluate(AppFlags.quests);
evaluation.value;   // bool
evaluation.reason;  // FlagEvaluationReason
evaluation.error;   // the exception, set on parseError
```

| `FlagEvaluationReason` | Meaning |
|---|---|
| `scalar` | The value is a plain `true` / `false` |
| `disabledInConfig` | `{"enabled": false}`: kill-switch, other keys are ignored |
| `ruleMatched` / `ruleNotMatched` | The JSON rules were evaluated against the context |
| `fallbackDefault` | The key is missing or empty: the flag's local `defaultValue` is used |
| `parseError` | The value is unreadable: the flag's local `defaultValue` is used |

Failures never throw. Pass `onError: (key, error, stackTrace) { ... }` to
`FeatureFlagService` to log them (source failures are reported with the key
`<init>` or `<refresh>`).

## Built-in rules

| Rule | JSON in Remote Config | Behavior |
|---|---|---|
| `UserIdsRule` | `{"onlyFor": ["uid1"]}` | Matches explicit `context.userId` values |
| `DateRangeRule` | `{"from": "2026-11-01T00:00:00Z", "until": "2026-12-01T00:00:00Z"}` | Inclusive UTC window using `context.now` (either bound optional) |
| `VersionRule` | `{"minVersion": "1.3.0", "minBuild": 20}` | Minimum (and optional `maxVersion` / `maxBuild`) version/build check |
| `FlavorRule` | `{"flavors": ["dev", "staging"]}` | Case-insensitive `context.flavor` match |
| `PlatformRule` | `{"platforms": ["android", "ios"]}` | Case-insensitive `context.platform` match |
| `PercentRule` | `{"percent": 25}` | Deterministic, monotonic bucketing by FNV-1a hash of `flagKey:userId` (optional `"salt"`) |
| `AttributeRule` | `{"attributes": {"auth_mode": "online", "role": ["parent", "admin"]}}` | Matches `context.attributes` (scalar equality or list membership) |
| Combinators | `all` / `any` / `not` | `AllRule`, `AnyRule`, `NotRule` for arbitrary nesting |

Multiple keys in the same JSON object are combined with an implicit logical
AND, and `"enabled": false` acts as a kill-switch:

```json
{
  "enabled": true,
  "minVersion": "1.3.0",
  "onlyFor": ["uid-beta"]
}
```

Nested combinators:

```json
{
  "enabled": true,
  "any": [
    {"onlyFor": ["uid-qa"]},
    {
      "all": [
        {"minVersion": "1.4.0"},
        {"percent": 25},
        {"not": {"flavors": ["prod"]}}
      ]
    }
  ]
}
```

### Strict parsing

A JSON value is accepted or rejected as a whole. Any of the following makes
the entire value invalid (`parseError`): the flag then silently uses its local
`defaultValue`, and nothing is partially applied.

- an unknown key (a typo such as `"onlyfor"`), or `"enabled"` inside `all`,
  `any` or `not` (it is only allowed at the top level)
- a wrong type (`"percent": "25"`, `"minBuild": 2.5`, `"onlyFor": "uid"`)
- `"salt"` without `"percent"`, or a `percent` outside 0 to 100
- an invalid version, date or calendar day
- an empty object (`{}`) at the top level or inside a combinator

To check a value before publishing it, parse it yourself: `FlagRuleParser()`
throws a `FormatException` that names the problem.

```dart
const FlagRuleParser().parse('{"enabled": true, "onlyFor": ["uid-beta"]}');
```

A rule that needs an input missing from the context never matches: `onlyFor`
and `percent` need `userId` (`percent: 100` always matches), `minVersion` needs
`appVersion`, `minBuild` needs `buildNumber`, `from` / `until` need `now`, and
`flavors` / `platforms` need their own field. Attribute values are compared
with `==`, so the type matters: `{"attributes": {"tier": 2}}` does not match
the string `'2'`, and an attribute absent from `context.attributes` never
matches.

## Firebase Remote Config adapter

`flutty_feature_flags` deliberately does not depend on `firebase_remote_config`
so it stays pure Dart and testable without Firebase. Wire your app's shared
`FirebaseRemoteConfig` instance with a thin adapter:

```dart
class RemoteConfigFlagSource implements FlagSource {
  RemoteConfigFlagSource(this._remoteConfig) {
    _sub = _remoteConfig.onConfigUpdated.listen((_) async {
      await _remoteConfig.activate();
      _changes.add(null);
    });
  }

  final FirebaseRemoteConfig _remoteConfig;
  final _changes = StreamController<void>.broadcast();
  StreamSubscription<RemoteConfigUpdate>? _sub;

  @override
  Future<void> init() async {
    await _remoteConfig.fetchAndActivate();
  }

  @override
  Future<void> refresh() async {
    await _remoteConfig.fetchAndActivate();
  }

  @override
  Object? getRawValue(String key) {
    final raw = _remoteConfig.getString(key);
    return raw.isEmpty ? null : raw;
  }

  @override
  Stream<void> get onChanges => _changes.stream;

  Future<void> dispose() async {
    await _sub?.cancel();
    await _changes.close();
  }
}
```

Tip: Firebase Remote Config throttles fetches (`minimumFetchInterval`, 12 h by
default). Rely on local `defaultValue`s until the first fetch completes and set
a short fetch interval on dev builds.

## Reusing `VersionRule` for app updates (`UpdatePolicy`)

`UpdatePolicy` reuses `VersionRule` and `FlagContext` against the same Remote
Config instance:

```dart
final policy = UpdatePolicy.tryParse(
  remoteConfig.getString('app_update'),
  // e.g. {"minRequired": "1.2.0", "minRecommended": "1.3.0"}
);

switch (policy?.evaluate(flags.context)) {
  case UpdateRequirement.required:
    // Show blocking update screen
  case UpdateRequirement.recommended:
    // Show dismissible update banner
  case UpdateRequirement.none || null:
    break;
}
```
