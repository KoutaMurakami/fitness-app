// 検索の予測候補のテスト。
// 候補を出す処理は画面やDBに依存しない単体テスト、
// 「候補の言葉がすべて実際の食品データで見つかる」ことは、本番と同じ食品データで確認する。

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/food_suggest.dart';
import 'package:fitness_app/data/meal_repository.dart';
import 'package:fitness_app/database/app_database.dart';

import 'helpers/test_foods.dart';

void main() {
  group('検索の予測候補', () {
    test('「鶏」と入力すると、鶏むね・鶏ももなどが候補に出る', () {
      final terms = suggestSearchTerms('鶏');
      expect(terms, containsAll(['鶏むね', '鶏もも']));
      expect(terms.length, lessThanOrEqualTo(6));
    });

    test('ひらがな・カタカナでも候補が出る(読みで一致)', () {
      expect(suggestSearchTerms('とり'), contains('鶏むね'));
      expect(suggestSearchTerms('ヨーグ'), contains('ヨーグルト'));
      expect(suggestSearchTerms('よーぐ'), contains('ヨーグルト'));
    });

    test('途中に含まれる言葉(むね)でも候補に出る', () {
      expect(suggestSearchTerms('むね'), contains('鶏むね'));
    });

    test('先頭が一致する候補は、途中に含まれるだけの候補より先に並ぶ', () {
      // 「き」: 読みが「き」で始まる候補(キャベツ・きゅうり・キウイ)が先、
      // 「鶏ひき肉」のように途中に「き」を含むだけの候補はその後ろ。
      final terms = suggestSearchTerms('き');
      expect(terms.take(3), unorderedEquals(['キャベツ', 'きゅうり', 'キウイ']));
      expect(terms.skip(3), contains('鶏ひき肉'));
    });

    test('すでに入力した言葉と同じ候補は出さない', () {
      expect(suggestSearchTerms('納豆'), isNot(contains('納豆')));
      expect(suggestSearchTerms('なっとう'), isNot(contains('納豆')));
    });

    test('空・空白だけの入力や、該当なしは候補なし', () {
      expect(suggestSearchTerms(''), isEmpty);
      expect(suggestSearchTerms('  '), isEmpty);
      expect(suggestSearchTerms('zzzzzz'), isEmpty);
    });

    test('自分で登録した食品の名前は、候補の先頭に出る', () {
      final terms = suggestSearchTerms('ほえい', extraTerms: ['ホエイプロテイン']);
      expect(terms.first, 'ホエイプロテイン');
    });

    test('候補の言葉は重複していない', () {
      final terms = popularTerms.map((e) => e.$1).toList();
      expect(terms.toSet().length, terms.length);
    });
  });

  group('候補の言葉と、実際の食品データ', () {
    // 食品データの取り込みは、このグループで1回だけ(ひな型)。各テストは、そのコピーで始める。
    late FoodsDbTemplate template;
    late List<FoodInfo> templateFoods;
    late AppDatabase db;
    late List<FoodInfo> foods;

    setUpAll(() async {
      template = await FoodsDbTemplate.create();
      final templateDb = template.open();
      templateFoods = await MealRepository(templateDb).loadSearchableFoods();
      await templateDb.close();
    });

    tearDownAll(() => template.dispose());

    setUp(() {
      db = template.open();
      foods = templateFoods;
    });

    tearDown(() async {
      await db.close();
    });

    test('候補の言葉(漢字の表記と、ひらがなの読みの両方)は、すべて実際の食品データで1件以上見つかる', () {
      final missing = [
        for (final (term, reading) in popularTerms)
          for (final word in [term, reading])
            if (!anyFoodMatches(foods, word)) word,
      ];
      expect(missing, isEmpty, reason: '検索しても見つからない候補: $missing');
    });
  });
}
