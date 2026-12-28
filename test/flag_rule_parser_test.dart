import 'package:flutty_feature_flags/flutty_feature_flags.dart';
import 'package:test/test.dart';

void main() {
  const parser = FlagRuleParser();

  group('FlagRuleParser scalar and empty inputs', () {
    test('returns null for null or empty string', () {
      expect(parser.parse(null), isNull);
      expect(parser.parse(''), isNull);
      expect(parser.parse('   '), isNull);
    });

    test('parses bool and string scalar booleans', () {
      expect(
        parser.parse(true),
        isA<ScalarFlagConfig>().having((c) => c.value, 'value', isTrue),
      );
      expect(
        parser.parse(false),
        isA<ScalarFlagConfig>().having((c) => c.value, 'value', isFalse),
      );
      expect(
        parser.parse('true'),
        isA<ScalarFlagConfig>().having((c) => c.value, 'value', isTrue),
      );
      expect(
        parser.parse(' FALSE '),
        isA<ScalarFlagConfig>().having((c) => c.value, 'value', isFalse),
      );
    });
  });

  group('FlagRuleParser JSON rules', () {
    test('parses FHT-18 flat combined example', () {
      final parsed = parser.parse(
        '{"enabled": true, "minVersion": "1.3.0", "onlyFor": ["uid-beta"]}',
      );
      expect(parsed, isA<RuleFlagConfig>());
      final rule = (parsed! as RuleFlagConfig).rule;

      expect(
        rule.evaluate(
          const FlagContext(userId: 'uid-beta', appVersion: '1.3.0'),
        ),
        isTrue,
      );
      expect(
        rule.evaluate(
          const FlagContext(userId: 'uid-beta', appVersion: '1.2.9'),
        ),
        isFalse,
      );
      expect(
        rule.evaluate(
          const FlagContext(userId: 'uid-other', appVersion: '1.3.0'),
        ),
        isFalse,
      );
    });

    test('short-circuits when enabled is false', () {
      final parsed = parser.parse(
        '{"enabled": false, "onlyFor": ["uid-beta"]}',
      );
      expect(parsed, isA<DisabledFlagConfig>());
    });

    test('parses enabled: true without rules as ScalarFlagConfig(true)', () {
      final parsed = parser.parse('{"enabled": true}');
      expect(
        parsed,
        isA<ScalarFlagConfig>().having((c) => c.value, 'value', isTrue),
      );
    });

    test('parses all built-in rules and nested combinators', () {
      final parsed = parser.parse({
        'enabled': true,
        'any': [
          {
            'onlyFor': ['uid-qa'],
          },
          {
            'all': [
              {'from': '2026-11-01T00:00:00Z', 'until': '2026-12-31T23:59:59Z'},
              {'minVersion': '1.3.0', 'minBuild': 20},
              {
                'flavors': ['staging', 'prod'],
              },
              {
                'platforms': ['android', 'ios'],
              },
              {'percent': 100},
              {
                'attributes': {'auth_mode': 'online'},
              },
              {
                'not': {
                  'attributes': {'role': 'blocked'},
                },
              },
            ],
          },
        ],
      });

      final rule = (parsed! as RuleFlagConfig).rule;

      // Matches QA user regardless of other fields.
      expect(rule.evaluate(const FlagContext(userId: 'uid-qa')), isTrue);

      // Matches full `all` branch.
      expect(
        rule.evaluate(
          FlagContext(
            userId: 'uid-regular',
            appVersion: '1.3.0',
            buildNumber: 20,
            flavor: 'prod',
            platform: 'android',
            now: DateTime.utc(2026, 12, 14),
            attributes: const {'auth_mode': 'online', 'role': 'parent'},
          ),
        ),
        isTrue,
      );

      // Blocked by `not` branch.
      expect(
        rule.evaluate(
          FlagContext(
            userId: 'uid-regular',
            appVersion: '1.3.0',
            buildNumber: 20,
            flavor: 'prod',
            platform: 'android',
            now: DateTime.utc(2026, 12, 14),
            attributes: const {'auth_mode': 'online', 'role': 'blocked'},
          ),
        ),
        isFalse,
      );
    });

    test('parses a platforms targeting rule', () {
      final parsed = parser.parse('{"platforms": ["ios"]}');
      final rule = (parsed! as RuleFlagConfig).rule;

      expect(rule.evaluate(const FlagContext(platform: 'ios')), isTrue);
      expect(rule.evaluate(const FlagContext(platform: 'android')), isFalse);
      expect(rule.evaluate(const FlagContext()), isFalse);
    });

    test('supports custom rule parsers', () {
      final customParser = FlagRuleParser(
        customParsers: {
          'minChildren': (value) {
            if (value is! int) throw const FormatException('expected int');
            return _MinChildrenRule(value);
          },
        },
      );

      final parsed = customParser.parse('{"enabled": true, "minChildren": 2}');
      final rule = (parsed! as RuleFlagConfig).rule;
      expect(
        rule.evaluate(const FlagContext(attributes: {'childrenCount': 3})),
        isTrue,
      );
      expect(
        rule.evaluate(const FlagContext(attributes: {'childrenCount': 1})),
        isFalse,
      );
    });
  });

  group('FlagRuleParser rejects malformed configs', () {
    for (final bad in <Object>[
      'not-json',
      '123',
      '[]',
      '{}',
      '{"enabled": "yes"}',
      '{"minVersoin": "1.3.0"}',
      '{"onlyFor": "uid1"}',
      '{"onlyFor": [123]}',
      '{"platforms": "android"}',
      '{"platforms": [123]}',
      '{"from": "not-a-date"}',
      '{"from": "2026-02-29T00:00:00Z"}',
      '{"until": "2026-04-31T00:00:00Z"}',
      '{"minVersion": "bad"}',
      '{"minBuild": -1}',
      '{"percent": "25"}',
      '{"percent": -1}',
      '{"percent": 100.1}',
      '{"percent": 250}',
      '{"salt": "v1"}',
      '{"all": "invalid"}',
      '{"not": []}',
      42,
    ]) {
      test('throws FormatException for $bad', () {
        expect(() => parser.parse(bad), throwsFormatException);
      });
    }
  });
}

class _MinChildrenRule extends FlagRule {
  const _MinChildrenRule(this.min);
  final int min;

  @override
  bool evaluate(FlagContext context, {String flagKey = ''}) {
    final count = context['childrenCount'];
    return count is int && count >= min;
  }
}
