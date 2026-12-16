import 'dart:async';

import 'package:flutty_feature_flags/flutty_feature_flags.dart';
import 'package:test/test.dart';

void main() {
  const questsFlag = FeatureFlag(
    key: 'ff_quests',
    defaultValue: false,
    description: 'Quests rollout',
  );
  const darkModeFlag = FeatureFlag(key: 'ff_dark_mode', defaultValue: true);

  group('FlagContext', () {
    test('copyWith replaces or merges attributes', () {
      const base = FlagContext(
        userId: 'u1',
        attributes: {'auth_mode': 'online', 'role': 'parent'},
      );

      final merged = base.copyWith(
        attributes: {'role': 'child', 'tier': 'pro'},
        mergeAttributes: true,
      );
      expect(merged['auth_mode'], 'online');
      expect(merged['role'], 'child');
      expect(merged['tier'], 'pro');

      final replaced = base.copyWith(attributes: {'only': 1});
      expect(replaced.attributes, {'only': 1});
    });
  });

  group('OverrideFlagSource', () {
    test(
      'overrides fallback values (including false) and emits onChanges',
      () async {
        const fallback = StaticFlagSource({'ff_quests': true});
        final source = OverrideFlagSource(fallback: fallback);

        var changeCount = 0;
        final sub = source.onChanges.listen((_) => changeCount++);

        expect(source.getRawValue('ff_quests'), isTrue);
        expect(source.hasOverride('ff_quests'), isFalse);

        source.setOverride('ff_quests', false);
        expect(source.getRawValue('ff_quests'), isFalse);
        expect(source.hasOverride('ff_quests'), isTrue);
        expect(source.overrides, {'ff_quests': false});

        source.removeOverride('ff_quests');
        expect(source.getRawValue('ff_quests'), isTrue);

        source.setOverride('ff_quests', '{"enabled": true}');
        source.clearOverrides();
        expect(source.overrides, isEmpty);

        await Future<void>.delayed(Duration.zero);
        expect(changeCount, 4);

        await sub.cancel();
        await source.dispose();
      },
    );
  });

  group('CompositeFlagSource', () {
    test('resolves first non-null source in priority order', () async {
      final primary = OverrideFlagSource(initialOverrides: {'ff_a': true});
      const secondary = StaticFlagSource({'ff_a': false, 'ff_b': 'true'});
      final composite = CompositeFlagSource([primary, secondary]);

      await composite.init();
      await composite.refresh();

      expect(composite.getRawValue('ff_a'), isTrue);
      expect(composite.getRawValue('ff_b'), 'true');
      expect(composite.getRawValue('ff_missing'), isNull);

      await composite.dispose();
      await primary.dispose();
    });
  });

  group('FeatureFlagService', () {
    test('evaluates scalar, rule, disabled, and fallback flags', () async {
      const source = StaticFlagSource({
        'ff_quests':
            '{"enabled": true, "minVersion": "1.3.0", "onlyFor": ["uid-beta"]}',
        'ff_killed': '{"enabled": false, "onlyFor": ["uid-beta"]}',
        'ff_scalar': 'true',
      });

      final service = FeatureFlagService(
        source: source,
        initialContext: const FlagContext(
          userId: 'uid-beta',
          appVersion: '1.3.0',
        ),
      );
      await service.init();

      final questsEval = service.evaluate(questsFlag);
      expect(questsEval.value, isTrue);
      expect(questsEval.reason, FlagEvaluationReason.ruleMatched);

      expect(service.isEnabled(questsFlag), isTrue);
      expect(
        service.isEnabled(
          questsFlag,
          context: const FlagContext(userId: 'uid-other', appVersion: '1.3.0'),
        ),
        isFalse,
      );

      final killedEval = service.evaluate(
        const FeatureFlag(key: 'ff_killed', defaultValue: true),
      );
      expect(killedEval.value, isFalse);
      expect(killedEval.reason, FlagEvaluationReason.disabledInConfig);

      final scalarEval = service.evaluate(
        const FeatureFlag(key: 'ff_scalar', defaultValue: false),
      );
      expect(scalarEval.value, isTrue);
      expect(scalarEval.reason, FlagEvaluationReason.scalar);

      final missingEval = service.evaluate(darkModeFlag);
      expect(missingEval.value, isTrue);
      expect(missingEval.reason, FlagEvaluationReason.fallbackDefault);

      expect(service.isEnabledKey('ff_scalar', defaultValue: false), isTrue);

      await service.dispose();
    });

    test('emits onChanges on context updates and source updates', () async {
      final overrides = OverrideFlagSource(
        fallback: const StaticFlagSource({'ff_quests': false}),
      );
      final service = FeatureFlagService(source: overrides);

      var notifications = 0;
      final sub = service.onChanges.listen((_) => notifications++);

      service.updateContext(const FlagContext(userId: 'uid-1'));
      overrides.setOverride('ff_quests', true);
      expect(service.isEnabled(questsFlag), isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(notifications, 2);

      await sub.cancel();
      await service.dispose();
      await overrides.dispose();
    });

    test('uses dynamic contextProvider when supplied', () async {
      var currentUser = 'u1';
      final service = FeatureFlagService(
        source: const StaticFlagSource({'ff_quests': '{"onlyFor": ["u2"]}'}),
        contextProvider: () => FlagContext(userId: currentUser),
      );

      expect(service.isEnabled(questsFlag), isFalse);
      currentUser = 'u2';
      expect(service.isEnabled(questsFlag), isTrue);

      await service.dispose();
    });

    test('falls back safely and reports errors on malformed values or throwing source', () async {
      final reported = <String>[];
      final source = _ThrowingFlagSource();
      final service = FeatureFlagService(
        source: source,
        onError: (key, error, _) => reported.add(key),
      );

      await service.init();
      await service.refresh();
      expect(reported, containsAll(['<init>', '<refresh>']));

      final throwingEval = service.evaluate(darkModeFlag);
      expect(throwingEval.value, isTrue);
      expect(throwingEval.reason, FlagEvaluationReason.parseError);
      expect(throwingEval.error, isNotNull);

      final badJsonService = FeatureFlagService(
        source: const StaticFlagSource({'ff_dark_mode': '{bad-json'}),
        onError: (key, _, _) => reported.add('bad:$key'),
      );
      final badEval = badJsonService.evaluate(darkModeFlag);
      expect(badEval.value, isTrue);
      expect(badEval.reason, FlagEvaluationReason.parseError);
      expect(reported, contains('bad:ff_dark_mode'));

      await service.dispose();
      await badJsonService.dispose();
    });
  });
}

final class _ThrowingFlagSource implements FlagSource {
  @override
  Future<void> init() async => throw StateError('init boom');

  @override
  Future<void> refresh() async => throw StateError('refresh boom');

  @override
  Object? getRawValue(String key) => throw StateError('read boom');

  @override
  Stream<void> get onChanges => const Stream<void>.empty();
}
