// 食品データ(assets/data/foods_mext2023.json)そのものの確認テスト。
// 変換スクリプトを作り直した時などに、データが壊れていないかをすぐ確かめられる。

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/nutrition_targets.dart';
import 'package:fitness_app/database/app_database.dart';

void main() {
  late Map<String, dynamic> data;
  late List<Map<String, dynamic>> foods;
  late List<String> nutrientKeys;

  setUpAll(() {
    data = jsonDecode(
      File(foodsAssetPath).readAsStringSync(),
    ) as Map<String, dynamic>;
    foods = (data['foods'] as List).cast<Map<String, dynamic>>();
    nutrientKeys = [
      for (final n in (data['nutrients'] as List).cast<Map<String, dynamic>>())
        n['key'] as String,
    ];
  });

  test('出典が記録されている', () {
    final source = data['source'] as Map<String, dynamic>;
    expect(source['name'], contains('日本食品標準成分表'));
    expect(source['publisher'], '文部科学省');
  });

  test('食品は2,538件で、食品番号が重複していない', () {
    expect(foods.length, 2538);
    final codes = foods.map((f) => f['code']).toSet();
    expect(codes.length, foods.length);
  });

  test('栄養素のコードが、アプリ側の表示名の定義(nutrientLabels)と一致している', () {
    expect(nutrientKeys.toSet(), nutrientLabels.keys.toSet());
  });

  test('すべての食品が、栄養素と同じ数の値を持ち、名前とエネルギーがある', () {
    for (final f in foods) {
      final values = f['values'] as List;
      expect(values.length, nutrientKeys.length, reason: '${f['code']}');
      expect((f['name'] as String).trim(), isNotEmpty, reason: '${f['code']}');
      expect(values[0], isNotNull, reason: '${f['code']} のエネルギー');
    }
  });

  test('値がマイナスや異常に大きい食品がない', () {
    for (final f in foods) {
      final values = (f['values'] as List).cast<num?>();
      for (var i = 0; i < values.length; i++) {
        final v = values[i];
        if (v == null) continue;
        expect(
          v,
          greaterThanOrEqualTo(0),
          reason: '${f['code']} ${nutrientKeys[i]}',
        );
      }
      // 1gあたり最大でも約9kcal(純粋な油脂)なので、100gで900kcalを大きく超えることはない。
      expect(
        (f['values'] as List)[0] as num,
        lessThan(950),
        reason: '${f['code']}',
      );
    }
  });

  test('公式の値と一致する代表的な食品(鶏卵 全卵 生 / 普通牛乳)', () {
    final egg = foods.firstWhere((f) => f['code'] == '12004');
    final milk = foods.firstWhere((f) => f['code'] == '13003');
    expect((egg['values'] as List)[nutrientKeys.indexOf('kcal')], 142);
    expect((milk['values'] as List)[nutrientKeys.indexOf('kcal')], 61);
    expect((milk['values'] as List)[nutrientKeys.indexOf('ca')], 110);
  });

  test('「1食分」の目安の食品番号が、すべて実在する', () {
    final codes = foods.map((f) => f['code']).toSet();
    final servings = jsonDecode(
      File('../tools/mext_import/servings.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final code in servings.keys) {
      expect(codes.contains(code), isTrue, reason: code);
    }
    expect(foods.where((f) => f['serving'] != null).length, servings.length);
  });
}
