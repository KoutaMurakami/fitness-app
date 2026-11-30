// 「自分の食品」の入力値の検証・換算のユニットテスト。
// 画面もDBも使わない、計算だけの処理なので素早く確認できる。

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/custom_food.dart';

// ホエイプロテイン1杯(30g)の栄養成分表示を想定した、正しい入力例。
CustomFoodInput whey({
  String name = 'ホエイプロテイン',
  String servingName = '1杯',
  double servingG = 30,
  bool perServing = true,
  Map<String, double>? values,
}) {
  return CustomFoodInput(
    name: name,
    servingName: servingName,
    servingG: servingG,
    perServing: perServing,
    values: values ?? {'kcal': 116, 'p': 24, 'f': 1.5, 'c': 2, 'ca': 100},
  );
}

void main() {
  group('toPer100g(100gあたりへの換算)', () {
    test('「1食あたり」は、1食の量(g)で割って100g分にする', () {
      final per100g = toPer100g(whey());
      // たんぱく質 24g ÷ 30g × 100 = 80g
      expect(per100g['p'], closeTo(80, 0.001));
      expect(per100g['kcal'], closeTo(386.667, 0.001));
      expect(per100g['ca'], closeTo(333.333, 0.001));
    });

    test('「100gあたり」は、そのままの値になる', () {
      final per100g = toPer100g(whey(perServing: false, servingG: 100));
      expect(per100g['p'], 24);
      expect(per100g['kcal'], 116);
    });

    test('空欄にした栄養素は含まれない', () {
      final per100g = toPer100g(whey());
      expect(per100g.containsKey('fe'), isFalse);
    });
  });

  group('validateCustomFood(入力の検証)', () {
    test('正しい入力は、問題なし(null)', () {
      expect(validateCustomFood(whey()), isNull);
    });

    test('食品名が空', () {
      expect(validateCustomFood(whey(name: '  ')), contains('食品名'));
    });

    test('1食の量が0以下', () {
      expect(validateCustomFood(whey(servingG: 0)), contains('1食の量'));
    });

    test('必須の栄養素(エネルギー・たんぱく質・脂質・炭水化物)が無い', () {
      for (final key in requiredCustomNutrients) {
        final values = {'kcal': 116.0, 'p': 24.0, 'f': 1.5, 'c': 2.0}
          ..remove(key);
        expect(
          validateCustomFood(whey(values: values)),
          isNotNull,
          reason: '$key が無い',
        );
      }
    });

    test('マイナスの数値', () {
      final values = {'kcal': 116.0, 'p': -1.0, 'f': 1.5, 'c': 2.0};
      expect(validateCustomFood(whey(values: values)), contains('マイナス'));
    });

    test('100gあたり900kcalを超える(1食あたりと100gあたりの取り違えなど)', () {
      // 1食30gで400kcal → 100gあたり1333kcal。
      final values = {'kcal': 400.0, 'p': 10.0, 'f': 5.0, 'c': 10.0};
      expect(validateCustomFood(whey(values: values)), contains('エネルギー'));
    });

    test('たんぱく質・脂質・炭水化物の合計が、100gあたり100gを超える', () {
      // 100gあたり: p80 + f20 + c10 = 110g(100gの食品に110gは入らない)。
      final values = {'kcal': 500.0, 'p': 80.0, 'f': 20.0, 'c': 10.0};
      final input = whey(perServing: false, servingG: 100, values: values);
      expect(validateCustomFood(input), contains('合計'));
    });
  });

  group('1食の表示名', () {
    test('呼び方があれば「呼び方 量g」', () {
      expect(servingLabelOf(whey()), '1杯 30g');
    });

    test('呼び方が空なら「1食 量g」。100gなら「100g」', () {
      expect(servingLabelOf(whey(servingName: '')), '1食 30g');
      expect(servingLabelOf(whey(servingName: '', servingG: 100)), '100g');
    });

    test('表示名から呼び方を取り出せる(編集画面用)', () {
      expect(servingNameFromLabel('1杯 30g', 30), '1杯');
      expect(servingNameFromLabel('1食 30g', 30), '');
      expect(servingNameFromLabel('100g', 100), '');
    });
  });

  test('保存した値(100gあたり)を、編集用の「1食あたり」に戻すと元の入力に近い値になる', () {
    final per100g = toPer100g(whey());
    final back = perServingValues(per100g, 30);
    expect(back['p'], closeTo(24, 0.01));
    expect(back['kcal'], closeTo(116, 0.01));
    expect(back['f'], closeTo(1.5, 0.01));
  });

  test('formatAmount: 整数は小数点なし、小数はそのまま', () {
    expect(formatAmount(30), '30');
    expect(formatAmount(1.5), '1.5');
    expect(formatAmount(386.6666666), '386.667');
  });
}
