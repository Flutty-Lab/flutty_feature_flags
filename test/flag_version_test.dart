import 'package:flutty_feature_flags/flutty_feature_flags.dart';
import 'package:test/test.dart';

void main() {
  group('FlagVersion', () {
    test('parses x.y.z and optional +build suffix', () {
      final plain = FlagVersion.tryParse('1.3.0');
      expect(plain, isNotNull);
      expect(plain!.segments, [1, 3, 0]);
      expect(plain.build, isNull);
      expect(plain.toString(), '1.3.0');

      final withBuild = FlagVersion.tryParse(' 1.3.0+20 ');
      expect(withBuild, isNotNull);
      expect(withBuild!.segments, [1, 3, 0]);
      expect(withBuild.build, 20);
      expect(withBuild.toString(), '1.3.0+20');
    });

    test('returns null for empty or malformed versions', () {
      expect(FlagVersion.tryParse(''), isNull);
      expect(FlagVersion.tryParse('   '), isNull);
      expect(FlagVersion.tryParse('1.a.0'), isNull);
      expect(FlagVersion.tryParse('1.-2.0'), isNull);
      expect(FlagVersion.tryParse('1.2.0+abc'), isNull);
      expect(FlagVersion.tryParse('1.2.0+-1'), isNull);
      expect(FlagVersion.tryParse('1.2.0+'), isNull);
    });

    test('compares segments numerically and treats missing segments as 0', () {
      final v12 = FlagVersion.tryParse('1.2')!;
      final v120 = FlagVersion.tryParse('1.2.0')!;
      final v110 = FlagVersion.tryParse('1.10.0')!;
      final v200 = FlagVersion.tryParse('2.0.0')!;

      expect(v12, equals(v120));
      expect(v12.hashCode, equals(v120.hashCode));
      expect(v120 < v110, isTrue);
      expect(v110 > v120, isTrue);
      expect(v110 <= v200, isTrue);
      expect(v200 >= v110, isTrue);
    });

    test('breaks ties by build number only when both specify one', () {
      final floor = FlagVersion.tryParse('1.3.0')!;
      final b10 = FlagVersion.tryParse('1.3.0+10')!;
      final b20 = FlagVersion.tryParse('1.3.0+20')!;

      expect(b10.compareTo(floor), 0);
      expect(b10 < b20, isTrue);
      expect(b20 > b10, isTrue);
    });
  });
}
