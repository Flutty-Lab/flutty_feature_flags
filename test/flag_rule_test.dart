import 'package:flutty_feature_flags/flutty_feature_flags.dart';
import 'package:test/test.dart';

void main() {
  group('ConstantRule', () {
    test('returns its constant value regardless of context', () {
      const ctx = FlagContext();
      expect(const ConstantRule(true).evaluate(ctx), isTrue);
      expect(const ConstantRule(false).evaluate(ctx), isFalse);
    });
  });

  group('UserIdsRule', () {
    const rule = UserIdsRule({'uid1', 'uid-beta'});

    test('matches when userId is in set', () {
      expect(rule.evaluate(const FlagContext(userId: 'uid1')), isTrue);
      expect(rule.evaluate(const FlagContext(userId: 'uid-beta')), isTrue);
    });

    test('does not match when userId is absent, empty, or not in set', () {
      expect(rule.evaluate(const FlagContext()), isFalse);
      expect(rule.evaluate(const FlagContext(userId: '')), isFalse);
      expect(rule.evaluate(const FlagContext(userId: 'uid-other')), isFalse);
    });
  });

  group('DateRangeRule', () {
    final from = DateTime.utc(2026, 11, 1);
    final until = DateTime.utc(2026, 12, 1);

    test('returns false when context.now is null (no internal clock)', () {
      final rule = DateRangeRule(from: from, until: until);
      expect(rule.evaluate(const FlagContext()), isFalse);
    });

    test('evaluates inclusive bounds in UTC', () {
      final rule = DateRangeRule(from: from, until: until);

      expect(
        rule.evaluate(FlagContext(now: DateTime.utc(2026, 10, 31, 23, 59, 59))),
        isFalse,
      );
      expect(rule.evaluate(FlagContext(now: from)), isTrue);
      expect(
        rule.evaluate(FlagContext(now: DateTime.utc(2026, 11, 15))),
        isTrue,
      );
      expect(rule.evaluate(FlagContext(now: until)), isTrue);
      expect(
        rule.evaluate(FlagContext(now: DateTime.utc(2026, 12, 1, 0, 0, 1))),
        isFalse,
      );
    });

    test('supports open-ended from-only or until-only ranges', () {
      final fromOnly = DateRangeRule(from: from);
      expect(
        fromOnly.evaluate(FlagContext(now: DateTime.utc(2026, 10, 1))),
        isFalse,
      );
      expect(
        fromOnly.evaluate(FlagContext(now: DateTime.utc(2030, 1, 1))),
        isTrue,
      );

      final untilOnly = DateRangeRule(until: until);
      expect(
        untilOnly.evaluate(FlagContext(now: DateTime.utc(2020, 1, 1))),
        isTrue,
      );
      expect(
        untilOnly.evaluate(FlagContext(now: DateTime.utc(2026, 12, 2))),
        isFalse,
      );
    });

    test('returns false for inverted range (from > until)', () {
      final inverted = DateRangeRule(from: until, until: from);
      expect(
        inverted.evaluate(FlagContext(now: DateTime.utc(2026, 11, 15))),
        isFalse,
      );
    });
  });

  group('VersionRule', () {
    test('checks minVersion and minBuild together', () {
      const rule = VersionRule(minVersion: '1.3.0', minBuild: 20);

      expect(
        rule.evaluate(const FlagContext(appVersion: '1.3.0', buildNumber: 20)),
        isTrue,
      );
      expect(
        rule.evaluate(const FlagContext(appVersion: '1.4.0', buildNumber: 25)),
        isTrue,
      );
      expect(
        rule.evaluate(const FlagContext(appVersion: '1.2.9', buildNumber: 25)),
        isFalse,
      );
      expect(
        rule.evaluate(const FlagContext(appVersion: '1.3.0', buildNumber: 19)),
        isFalse,
      );
    });

    test(
      'extracts build number from appVersion +build when buildNumber is null',
      () {
        const rule = VersionRule(minVersion: '1.3.0', minBuild: 20);
        expect(
          rule.evaluate(const FlagContext(appVersion: '1.3.0+20')),
          isTrue,
        );
        expect(
          rule.evaluate(const FlagContext(appVersion: '1.3.0+19')),
          isFalse,
        );
        expect(rule.evaluate(const FlagContext(appVersion: '1.3.0')), isFalse);
      },
    );

    test('supports maxVersion and maxBuild', () {
      const rule = VersionRule(
        minVersion: '1.0.0',
        maxVersion: '2.0.0',
        maxBuild: 50,
      );
      expect(
        rule.evaluate(const FlagContext(appVersion: '1.5.0', buildNumber: 50)),
        isTrue,
      );
      expect(
        rule.evaluate(const FlagContext(appVersion: '2.0.1', buildNumber: 10)),
        isFalse,
      );
      expect(
        rule.evaluate(const FlagContext(appVersion: '1.5.0', buildNumber: 51)),
        isFalse,
      );
    });

    test(
      'uses context.buildNumber when minVersion/maxVersion carries +build',
      () {
        const rule = VersionRule(minVersion: '1.3.0+20');
        expect(
          rule.evaluate(
            const FlagContext(appVersion: '1.3.0', buildNumber: 19),
          ),
          isFalse,
        );
        expect(
          rule.evaluate(
            const FlagContext(appVersion: '1.3.0', buildNumber: 20),
          ),
          isTrue,
        );
      },
    );

    test('returns false when version is missing or unparseable', () {
      const rule = VersionRule(minVersion: '1.3.0');
      expect(rule.evaluate(const FlagContext()), isFalse);
      expect(rule.evaluate(const FlagContext(appVersion: 'invalid')), isFalse);
    });
  });

  group('FlavorRule', () {
    const rule = FlavorRule({'dev', 'staging'});

    test('matches case-insensitively', () {
      expect(rule.evaluate(const FlagContext(flavor: 'dev')), isTrue);
      expect(rule.evaluate(const FlagContext(flavor: 'STAGING')), isTrue);
      expect(rule.evaluate(const FlagContext(flavor: 'prod')), isFalse);
      expect(rule.evaluate(const FlagContext()), isFalse);
    });
  });

  group('PlatformRule', () {
    const rule = PlatformRule({'android', 'ios'});

    test('matches case-insensitively', () {
      expect(rule.evaluate(const FlagContext(platform: 'android')), isTrue);
      expect(rule.evaluate(const FlagContext(platform: 'IOS')), isTrue);
      expect(rule.evaluate(const FlagContext(platform: 'web')), isFalse);
      expect(rule.evaluate(const FlagContext()), isFalse);
    });

    test('never matches a blank platform', () {
      expect(rule.evaluate(const FlagContext(platform: '')), isFalse);
      expect(rule.evaluate(const FlagContext(platform: '  ')), isFalse);
    });
  });

  group('PercentRule', () {
    test('handles 0% and 100% edge cases even without userId', () {
      expect(const PercentRule(0).evaluate(const FlagContext()), isFalse);
      expect(
        const PercentRule(0).evaluate(const FlagContext(userId: 'uid1')),
        isFalse,
      );
      expect(const PercentRule(100).evaluate(const FlagContext()), isTrue);
      expect(
        const PercentRule(100).evaluate(const FlagContext(userId: 'uid1')),
        isTrue,
      );
    });

    test('requires userId for partial rollouts', () {
      expect(const PercentRule(50).evaluate(const FlagContext()), isFalse);
      expect(
        const PercentRule(50).evaluate(const FlagContext(userId: '')),
        isFalse,
      );
    });

    test('is deterministic, monotonic, and salted by flagKey', () {
      const r10 = PercentRule(10);
      const r25 = PercentRule(25);
      const r50 = PercentRule(50);

      var hits25 = 0;
      var differentSaltDiffs = 0;
      const sampleSize = 2000;

      for (var i = 0; i < sampleSize; i++) {
        final ctx = FlagContext(userId: 'user-$i');
        final in10 = r10.evaluate(ctx, flagKey: 'ff_quests');
        final in25 = r25.evaluate(ctx, flagKey: 'ff_quests');
        final in50 = r50.evaluate(ctx, flagKey: 'ff_quests');

        // Deterministic repeat
        expect(r25.evaluate(ctx, flagKey: 'ff_quests'), in25);

        // Monotonicity: 10% subset of 25% subset of 50%
        if (in10) expect(in25, isTrue);
        if (in25) expect(in50, isTrue);

        if (in25) hits25++;

        final inOtherFlag = r25.evaluate(ctx, flagKey: 'ff_other');
        if (in25 != inOtherFlag) differentSaltDiffs++;
      }

      // 25% of 2000 = 500; allow comfortable statistical margin.
      expect(hits25, inInclusiveRange(420, 580));
      // Different flag keys must not assign identical cohorts.
      expect(differentSaltDiffs, greaterThan(400));
    });

    test('honors explicit salt over flagKey', () {
      final b1 = PercentRule.bucketFor('user-42', salt: 'custom');
      final rule = PercentRule(b1 + 0.01, salt: 'custom');
      expect(
        rule.evaluate(const FlagContext(userId: 'user-42'), flagKey: 'ff_a'),
        isTrue,
      );
      expect(
        rule.evaluate(const FlagContext(userId: 'user-42'), flagKey: 'ff_b'),
        isTrue,
      );
    });
  });

  group('AttributeRule', () {
    const rule = AttributeRule({
      'auth_mode': 'online',
      'role': ['parent', 'admin'],
    });

    test('matches scalar equality and list membership', () {
      expect(
        rule.evaluate(
          const FlagContext(
            attributes: {'auth_mode': 'online', 'role': 'parent'},
          ),
        ),
        isTrue,
      );
      expect(
        rule.evaluate(
          const FlagContext(
            attributes: {'auth_mode': 'offline', 'role': 'parent'},
          ),
        ),
        isFalse,
      );
      expect(
        rule.evaluate(
          const FlagContext(
            attributes: {'auth_mode': 'online', 'role': 'child'},
          ),
        ),
        isFalse,
      );
      expect(
        rule.evaluate(const FlagContext(attributes: {'auth_mode': 'online'})),
        isFalse,
      );
    });
  });

  group('Combinators', () {
    test('AllRule, AnyRule, NotRule compose arbitrarily', () {
      const ctx = FlagContext(
        userId: 'uid-beta',
        appVersion: '1.3.0',
        flavor: 'prod',
      );

      const allRule = AllRule([
        UserIdsRule({'uid-beta'}),
        VersionRule(minVersion: '1.3.0'),
      ]);
      expect(allRule.evaluate(ctx), isTrue);
      expect(const AllRule([]).evaluate(ctx), isTrue);

      const anyRule = AnyRule([
        FlavorRule({'dev'}),
        UserIdsRule({'uid-beta'}),
      ]);
      expect(anyRule.evaluate(ctx), isTrue);
      expect(const AnyRule([]).evaluate(ctx), isFalse);

      const notRule = NotRule(FlavorRule({'dev'}));
      expect(notRule.evaluate(ctx), isTrue);
      expect(const NotRule(FlavorRule({'prod'})).evaluate(ctx), isFalse);
    });
  });
}
