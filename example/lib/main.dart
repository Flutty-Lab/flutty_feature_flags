import 'dart:io';

import 'package:flutty_feature_flags/flutty_feature_flags.dart';

/// Example app flag catalog (`ff_` prefix coexists cleanly with other Remote
/// Config keys).
abstract final class AppFlags {
  static const quests = FeatureFlag(
    key: 'ff_quests',
    defaultValue: false,
    description: 'Gamified quests rollout',
  );

  static const newOnboarding = FeatureFlag(
    key: 'ff_new_onboarding',
    defaultValue: false,
    description: 'Gradual percentage rollout',
  );
}

Future<void> main() async {
  // In production, plug a thin Firebase Remote Config adapter implementing
  // FlagSource. Here we use StaticFlagSource wrapped with OverrideFlagSource.
  const remote = StaticFlagSource({
    'ff_quests':
        '{"enabled": true, "minVersion": "1.3.0", "onlyFor": ["uid-beta"]}',
    'ff_new_onboarding': '{"enabled": true, "percent": 25}',
    'app_update': '{"minRequired": "1.2.0", "minRecommended": "1.3.0"}',
  });

  final overrides = OverrideFlagSource(fallback: remote);

  final flags = FeatureFlagService(
    source: overrides,
    initialContext: FlagContext(
      userId: 'uid-beta',
      appVersion: '1.3.0',
      buildNumber: 24,
      flavor: 'staging',
      now: DateTime.utc(2026, 12, 14),
      attributes: const {'auth_mode': 'online', 'role': 'parent'},
    ),
  );

  await flags.init();

  stdout.writeln('ff_quests: ${flags.isEnabled(AppFlags.quests)}');
  stdout.writeln(
    'ff_new_onboarding: ${flags.isEnabled(AppFlags.newOnboarding)}',
  );

  // Local dev override takes precedence immediately.
  overrides.setOverride(AppFlags.newOnboarding.key, true);
  stdout.writeln(
    'ff_new_onboarding (overridden): ${flags.isEnabled(AppFlags.newOnboarding)}',
  );

  // Reuse the same VersionRule + FlagContext engine for UpdatePolicy.
  final policy = UpdatePolicy.tryParse(remote.getRawValue('app_update'));
  stdout.writeln('update requirement: ${policy?.evaluate(flags.context)}');

  await flags.dispose();
  await overrides.dispose();
}
