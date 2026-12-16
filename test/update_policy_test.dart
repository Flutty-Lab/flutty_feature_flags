import 'package:flutty_feature_flags/flutty_feature_flags.dart';
import 'package:test/test.dart';

void main() {
  group('UpdatePolicy', () {
    test('parses JSON string and Map', () {
      final fromString = UpdatePolicy.tryParse(
        '{"minRequired": "1.2.0", "minRecommended": "1.3.0"}',
      );
      expect(fromString, isNotNull);
      expect(fromString!.minRequired, '1.2.0');
      expect(fromString.minRecommended, '1.3.0');

      final fromMap = UpdatePolicy.tryParse({
        'minRequired': '1.0.0',
        'minRecommended': '',
      });
      expect(fromMap, isNotNull);
      expect(fromMap!.minRequired, '1.0.0');
      expect(fromMap.minRecommended, isNull);

      expect(UpdatePolicy.tryParse(null), isNull);
      expect(UpdatePolicy.tryParse(''), isNull);
      expect(UpdatePolicy.tryParse('{bad'), isNull);
    });

    test('evaluates required, recommended, and none using VersionRule', () {
      const policy = UpdatePolicy(
        minRequired: '1.2.0',
        minRecommended: '1.3.0',
      );

      expect(
        policy.evaluate(const FlagContext(appVersion: '1.1.9')),
        UpdateRequirement.required,
      );
      expect(
        policy.evaluate(const FlagContext(appVersion: '1.2.0')),
        UpdateRequirement.recommended,
      );
      expect(
        policy.evaluate(const FlagContext(appVersion: '1.2.5')),
        UpdateRequirement.recommended,
      );
      expect(
        policy.evaluate(const FlagContext(appVersion: '1.3.0')),
        UpdateRequirement.none,
      );
      expect(
        policy.evaluate(const FlagContext(appVersion: '2.0.0')),
        UpdateRequirement.none,
      );
    });

    test('uses context.buildNumber when floor specifies +build', () {
      const policy = UpdatePolicy(minRequired: '1.3.0+20');
      expect(
        policy.evaluate(
          const FlagContext(appVersion: '1.3.0', buildNumber: 19),
        ),
        UpdateRequirement.required,
      );
      expect(
        policy.evaluate(
          const FlagContext(appVersion: '1.3.0', buildNumber: 20),
        ),
        UpdateRequirement.none,
      );
    });

    test('returns none safely when version or floor is missing/unreadable', () {
      const policy = UpdatePolicy(
        minRequired: '1.2.0',
        minRecommended: '1.3.0',
      );
      expect(policy.evaluate(const FlagContext()), UpdateRequirement.none);
      expect(
        policy.evaluate(const FlagContext(appVersion: 'not-a-version')),
        UpdateRequirement.none,
      );

      const brokenPolicy = UpdatePolicy(minRequired: 'not-a-version');
      expect(
        brokenPolicy.evaluate(const FlagContext(appVersion: '1.0.0')),
        UpdateRequirement.none,
      );
    });
  });
}
