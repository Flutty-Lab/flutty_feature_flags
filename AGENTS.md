# AGENTS.md — flutty_feature_flags

Pure Dart package (`pub.dev: flutty_feature_flags`) providing client-side
feature flag evaluation: injectable `FlagContext`, composable built-in rules
parsed from JSON, pluggable `FlagSource` backends, reactive
`FeatureFlagService`, and `UpdatePolicy`. Lives in the `flutty_core`
workspace.

## Big picture

- `lib/src/flag_context.dart` — `FlagContext`: immutable inputs (`userId`,
  `appVersion`, `buildNumber`, `flavor`, `platform`, `now`, extensible
  `attributes`). Never calls `DateTime.now()` internally.
- `lib/src/flag_version.dart` — `FlagVersion`: `x.y.z` + optional `+build`
  parser and comparator.
- `lib/src/flag_rule.dart` — `FlagRule` hierarchy: `ConstantRule`,
  `UserIdsRule`, `DateRangeRule`, `VersionRule`, `FlavorRule`, `PlatformRule`,
  `PercentRule` (32-bit FNV-1a JS-safe hash), `AttributeRule`, `AllRule`,
  `AnyRule`, `NotRule`.
- `lib/src/flag_rule_parser.dart` — `FlagRuleParser`: parses scalar booleans
  and JSON rule objects into `ParsedFlagConfig` (`ScalarFlagConfig`,
  `DisabledFlagConfig`, `RuleFlagConfig`), with optional `customParsers`.
- `lib/src/flag_source.dart` — `FlagSource` interface + `StaticFlagSource`,
  `OverrideFlagSource`, `CompositeFlagSource`.
- `lib/src/feature_flag.dart` — `FeatureFlag`, `FlagEvaluation`,
  `FlagEvaluationReason`.
- `lib/src/feature_flag_service.dart` — `FeatureFlagService`: safe evaluator
  that never throws and emits `onChanges` on source/context updates.
- `lib/src/update_policy.dart` — `UpdatePolicy` and `UpdateRequirement`,
  reusing `VersionRule` and `FlagContext`.

## Conventions agents should follow

- **Pure Dart, zero runtime dependencies**: never import Flutter, Firebase,
  GetIt, or platform plugins in `lib/` — keeps `pana` at 6/6 platforms and
  160/160 points.
- **No `DateTime.now()` inside the package**: `DateRangeRule` only reads
  `FlagContext.now` and returns `false` when it is `null`.
- **Safe fallback is the contract**: invalid JSON, unknown keys, type
  mismatches, or throwing sources must never crash the app;
  `FeatureFlagService` always returns `flag.defaultValue` and forwards errors
  to `onError`.
- **Cross-platform deterministic hashing**: `PercentRule.bucketFor` uses
  shift-add 32-bit FNV-1a so results are identical on Dart VM and JS/Web.
- Code, dartdoc and docs are in English (workspace convention).

## Tests

```bash
flutter test   # from packages/flutty_feature_flags
```
