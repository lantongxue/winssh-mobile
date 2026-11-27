import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/l10n/translations.dart';

/// i18n 完整性：zh/en 键集合一致、占位符一致、无空值。
void main() {
  final keys = AppTranslations().keys;
  final zh = keys['zh']!;
  final en = keys['en']!;

  test('zh and en have identical key sets', () {
    expect(zh.keys.toSet().difference(en.keys.toSet()), isEmpty);
    expect(en.keys.toSet().difference(zh.keys.toSet()), isEmpty);
  });

  test('no empty translation values', () {
    for (final entry in {...zh, ...en}.entries) {
      expect(entry.value.trim(), isNotEmpty, reason: entry.key);
    }
  });

  test('placeholders match between zh and en', () {
    final re = RegExp(r'@(\w+)');
    Set<String> params(String s) =>
        re.allMatches(s).map((m) => m.group(1)!).toSet();
    for (final key in zh.keys) {
      expect(
        params(zh[key]!),
        params(en[key]!),
        reason: 'placeholder mismatch for $key',
      );
    }
  });
}
