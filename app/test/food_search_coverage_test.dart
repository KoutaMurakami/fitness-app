// 食品検索の網羅と誤ヒットのテスト(本番と同じ食品データを使う)。
//
// 成分表は「えだまめ」「まだい」のようにひらがなで書く食品や、「木綿豆腐」「焼き竹輪」のように漢字で書く食品が
// 混ざっていて、「枝豆」「とうふ」「ちくわ」と入力しても見つからない問題があった。
// 逆に、短い語を名前の一部としてゆるく探すと、「いか」で「すいか」が出るような誤りも起きる。
// どちらも再発しないよう、次の4点を確かめる。
//  1. よく入力される食品名(漢字・ひらがな・カタカナ)が見つかる
//  2. 対応表の語が、実際の成分表に存在する(綴りの間違い・古くなった項目の検出)
//  3. 対応表の表記で検索した結果に、無関係な食品が混ざらない(全項目を自動で確認)
//  4. 除外リストの語(すいか・いかなご など)が、狙いどおり外れる

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/food_search.dart';
import 'package:fitness_app/data/meal_repository.dart';
import 'package:fitness_app/database/app_database.dart';

import 'helpers/test_foods.dart';

// 見つかるべき食品名(日常の言い方・漢字の表記)。
const _mustBeFound = <String>[
  // 野菜・いも・きのこ
  '大根', '白菜', '長ねぎ', 'ねぎ', '茄子', 'なす', '胡瓜', 'きゅうり', '南瓜', 'かぼちゃ', '牛蒡', 'ごぼう',
  '蓮根', 'れんこん', '枝豆', 'えだまめ', '春菊', '水菜', '青梗菜', 'チンゲン菜', 'ニラ', '韮', '生姜',
  'しょうが', 'にんにく', '大蒜', '椎茸', 'しいたけ', '舞茸', 'まいたけ', '榎', 'えのき', 'しめじ',
  'エリンギ', '山芋', '長芋', '里芋', 'さといも', '筍', 'たけのこ', '蕪', 'かぶ', 'ゴーヤ', '苦瓜',
  'オクラ', 'とうもろこし', 'コーン', '玉蜀黍', '豆苗', 'もやし', '小松菜', 'ほうれん草', 'ブロッコリー',
  'カリフラワー', 'レタス', 'キャベツ', 'セロリ', 'パプリカ', 'ピーマン', 'ズッキーニ', 'アスパラ',
  'トマト', 'ミニトマト', 'じゃがいも', 'さつまいも', '薩摩芋', 'にんじん', '人参', '玉ねぎ', '玉葱',
  '蒟蒻', 'こんにゃく', 'ごま', '胡麻', 'しらたき', '梅干し', 'キムチ',
  // 大豆製品・調味料
  '納豆', '豆腐', '木綿豆腐', '絹ごし豆腐', '油揚げ', '厚揚げ', '高野豆腐', 'きな粉', '味噌', '醤油', '豆乳',
  // 肉
  '鶏むね', '鶏むね肉', 'とりむね肉', 'むね肉', '鶏もも', '鶏もも肉', 'もも肉', 'ささみ', 'ささみ肉',
  '手羽先', '手羽元', 'レバー', '鶏レバー', '砂肝', '豚バラ', '豚バラ肉', 'ロース', 'ヒレ', '牛タン', 'ハラミ',
  '豚ひき肉', 'ひき肉', 'ハム', 'ベーコン', 'ソーセージ', 'ウインナー', '豚肉', '牛肉', '鶏肉', '牛もも肉',
  // 魚介
  '鮭',
  'サーモン',
  '鯖',
  'さば',
  '鰯',
  'いわし',
  '鯵',
  'あじ',
  '秋刀魚',
  'さんま',
  '鰤',
  'ぶり',
  '鯛',
  '鱈',
  'たら',
  '鰻',
  'うなぎ',
  '鮪',
  'まぐろ',
  'ツナ',
  '鰹',
  'かつお',
  '蛸',
  'たこ',
  '烏賊',
  'いか',
  '海老',
  'えび',
  '蟹', 'かに', '帆立', 'ほたて', '牡蠣', '蜆', 'しじみ', '浅利', 'あさり', '明太子', '数の子', 'ちくわ',
  'かまぼこ', 'しらす', 'ししゃも', '鰆', '鰈', 'かれい', '鯉', 'いくら', 'たらこ',
  // 卵・乳
  '卵', 'たまご', '玉子', 'ゆで卵', 'ゆでたまご', '茹で卵', '卵黄', '卵白', '牛乳', 'ヨーグルト', 'チーズ',
  'バター', '生クリーム',
  // 主食
  'ご飯', 'ごはん', '玄米', '白米', '餅', '食パン', 'パン', 'うどん', '蕎麦', 'そば', 'そうめん', '素麺',
  'パスタ', 'ラーメン', '中華麺', '米粉', '小麦粉', 'オートミール', 'コーンフレーク', 'おにぎり', '餃子',
  'お粥', 'おかゆ', '焼き鮭', '焼き鳥', '焼きそば',
  // 果物・種実
  '林檎', 'りんご', '蜜柑', 'みかん', '苺', 'いちご', '葡萄', 'ぶどう', '桃', '梨', '柿', '西瓜', 'すいか',
  '檸檬', 'レモン', '柚子', 'ゆず', 'バナナ', 'パイナップル', 'マンゴー', 'キウイ', 'ブルーベリー',
  'アボカド', 'オレンジ', 'グレープフルーツ', 'さくらんぼ', '無花果', 'いちじく', 'メロン', '干し柿',
  'プルーン', 'レーズン', 'アーモンド', 'くるみ', '胡桃', 'カシューナッツ', 'ピーナッツ', '落花生', '栗',
  // 海藻・その他
  'わかめ', '若布', 'ひじき', '鹿尾菜', '昆布', 'こんぶ', '海苔', 'のり', 'もずく', '寒天', '砂糖', '蜂蜜',
  'はちみつ', 'ジャム', 'マヨネーズ', 'ケチャップ',
];

// ひらがな・カタカナで入力されることが多い、成分表では漢字で書かれている食品や、日常の言い方。
const _mustBeFoundKana = <String>[
  'とうふ',
  'もめんどうふ',
  'きぬごしどうふ',
  'あぶらあげ',
  'あつあげ',
  'こうやどうふ',
  'ゆば',
  'きなこ',
  'しょうゆ',
  'さとう',
  'しお',
  'たまご',
  'なっとう',
  'ぎゅうにゅう',
  'はくまい',
  'げんまい',
  'しょくぱん',
  'こむぎこ',
  'こめこ',
  'もち',
  'ふ',
  'ちくわ',
  'かまぼこ',
  'はんぺん',
  'さつまあげ',
  'おかゆ',
  'おにぎり',
  'ぎゅうにく',
  'ぶたにく',
  'とりにく',
  'からあげ',
  'とんかつ',
  'てんぷら',
  'コロッケ',
  'ハンバーグ',
  'カレー',
  'ラーメン',
  'うどん',
  'そうめん',
  'スパゲッティ',
  'パスタ',
  'マカロニ',
  'ピザ',
  'シチュー',
  'おでん',
  'おこのみやき',
  'やきそば',
  'チャーハン',
  'しゅうまい',
  'ぎょうざ',
  'ちまき',
  'ようかん',
  'だいふく',
  'どらやき',
  'せんべい',
  'ポテトチップス',
  'チョコレート',
  'アイスクリーム',
  'プリン',
  'ゼリー',
  'ケーキ',
  'クッキー',
  'ビスケット',
  'ヨーグルト',
  'チーズ',
  'バター',
  'マーガリン',
  'マヨネーズ',
  'ケチャップ',
  'ソース',
  'ドレッシング',
  'さけ',
  'さば',
  'あじ',
  'いわし',
  'さんま',
  'ぶり',
  'たい',
  'たら',
  'まぐろ',
  'かつお',
  'えび',
  'いか',
  'たこ',
  'かに',
  'ほたて',
  'かき',
  'あさり',
  'しじみ',
  'うなぎ',
  'しらす',
  'ししゃも',
  'めんたいこ',
  'たらこ',
  'いくら',
  'かずのこ',
  'ツナ',
  'とり',
  'ぶた',
  'うし',
  'ささみ',
  'むね',
  'もも',
  'ひれ',
  'ろーす',
  'ばら',
  'レバー',
  'ハム',
  'ベーコン',
  'ソーセージ',
  'ウインナー',
  'ひきにく',
  'にんじん',
  'だいこん',
  'たまねぎ',
  'じゃがいも',
  'さつまいも',
  'かぼちゃ',
  'ほうれんそう',
  'こまつな',
  'キャベツ',
  'レタス',
  'トマト',
  'きゅうり',
  'なす',
  'ピーマン',
  'ブロッコリー',
  'もやし',
  'ねぎ',
  'ごぼう',
  'れんこん',
  'しいたけ',
  'しめじ',
  'えのき',
  'まいたけ',
  'こんにゃく',
  'わかめ',
  'ひじき',
  'のり',
  'こんぶ',
  'もずく',
  'りんご',
  'みかん',
  'バナナ',
  'いちご',
  'ぶどう',
  'なし',
  'すいか',
  'メロン',
  'キウイ',
  'レモン',
  'オレンジ',
  'アボカド',
  'ごま',
  'くるみ',
  'アーモンド',
  'ピーナッツ',
  'はちみつ',
  'ジャム',
];

// 成分表の食品名を、空白で区切った語に分ける(検索キーの作り方と同じ区切り)。
List<String> _tokensOf(String name) => [
  for (final t in name.split(RegExp(r'[\s　]+')))
    if (normalizeForSearch(t).isNotEmpty) normalizeForSearch(t),
];

void main() {
  // 食品データの取り込みは、このファイルで1回だけ(ひな型)。各テストは、そのコピーで始める。
  // (以前は、11個のテストごとに約2.5秒の取り込みをやり直していた)
  late FoodsDbTemplate template;
  late List<FoodInfo> templateFoods;
  late AppDatabase db;
  late MealRepository repo;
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
    repo = MealRepository(db);
    // 検索用の食品一覧は、どのテストでも同じ内容で、書き換えないので共有する。
    foods = templateFoods;
  });

  tearDown(() async {
    await db.close();
  });

  // 見つからない語の一覧。「見つかるか」だけを見るので、最初の1件で止める(searchFoods と同じ判定)。
  List<String> missing(List<String> words) => [
    for (final word in words)
      if (!anyFoodMatches(foods, word)) word,
  ];

  // 検索結果の食品名(上限なし)。
  List<String> hitNames(String word) => [
    for (final f in repo.searchFoods(foods, word, limit: 5000).foods)
      f.food.name,
  ];

  group('1. よく入力される食品名が見つかる', () {
    test('漢字・ひらがな・カタカナの食品名(約260語)', () {
      expect(missing(_mustBeFound), isEmpty);
    });

    test('成分表では漢字で書かれている食品を、ひらがな・カタカナで入力した場合(約160語)', () {
      expect(missing(_mustBeFoundKana), isEmpty);
    });

    test('「鶏むね肉」「ゆで卵」「枝豆」のように、成分表と書き方が違っても、狙った食品が先頭に近い', () {
      List<String?> codes(String q) => [
        for (final f in repo.searchFoods(foods, q, limit: 10).foods)
          f.food.sourceCode,
      ];
      expect(codes('鶏むね肉').first, codeChickenBreast); // にわとり 若どり むね 皮なし 焼き
      expect(codes('ゆで卵').first, '12005'); // 鶏卵 全卵 ゆで
      // 枝豆: 成分表は「えだまめ 生」(生・ゆで・冷凍の3品目)。
      final edamame = repo.searchFoods(foods, '枝豆').foods;
      expect(edamame.map((f) => f.food.name), contains('えだまめ 生'));
      expect(edamame.length, 3);
    });
  });

  group('2. 対応表の語が、実際の成分表に存在する', () {
    test('対応表のすべての語が、成分表の食品名のどこかに(食品群の条件も含めて)ある', () {
      final json = jsonDecode(
        File(foodsAssetPath).readAsStringSync(),
      ) as Map<String, dynamic>;
      final all = (json['foods'] as List).cast<Map<String, dynamic>>();
      // 「正規化した語」ごとに、その語がある食品の食品群。
      final groupsByToken = <String, Set<String?>>{};
      for (final f in all) {
        for (final token in _tokensOf(f['name'] as String)) {
          (groupsByToken[token] ??= {}).add(f['group'] as String?);
        }
      }

      final dead = <String>[];
      for (final (tokens, words, category) in searchAlternates) {
        for (final token in tokens) {
          final groups = groupsByToken[normalizeForSearch(token)];
          final exists =
              groups != null && (category == null || groups.contains(category));
          if (!exists) dead.add('$token→$words(${category ?? '-'})');
        }
      }
      expect(dead, isEmpty, reason: '成分表に存在しない対応表の語: $dead');
    });
  });

  group('3. 対応表の表記で検索しても、無関係な食品は混ざらない', () {
    test('対応表のすべての表記について、当たった食品は、名前か別名にその表記を含むか、対応表でその表記になる語を持つ食品だけ', () {
      // 対応表の表記(正規化)と、その表記になる成分表の語・食品群。
      final alternates = [
        for (final (tokens, words, category) in searchAlternates)
          (
            {for (final t in tokens) normalizeForSearch(t)},
            [for (final w in words.split(' ')) normalizeForSearch(w)],
            category,
          ),
      ];
      final allWords = {for (final a in alternates) ...a.$2};
      // 複数の対応表の行の表記を組み合わせた、正しい当たり(語ごとに別の行から来るため、下の判定に載らない)。
      final legitCombos = {
        for (final e in const {
          'とりからあげ': 'から揚げ',
          '鶏から揚げ': 'から揚げ',
          '鶏唐揚げ': 'から揚げ',
          '烏賊フライ': 'フライ',
          '焼きちくわ': '豆腐竹輪',
          '焼きとうふ': '豆腐竹輪',
        }.entries)
          normalizeForSearch(e.key): e.value,
      };

      final unexpected = <String>[];
      for (final word in allWords) {
        // 検索語 word を含む表記を持つ対応表の行(「大根」を検索したら、「二十日大根」の行も正しい当たり)。
        final origins = [
          for (final a in alternates)
            if (a.$2.any((w) => w.contains(word))) a,
        ];
        for (final f in repo.searchFoods(foods, word, limit: 5000).foods) {
          final tokens = _tokensOf(f.food.name);
          final literal = tokens.join().contains(word); // 名前そのものに含まれる
          final inAlias = (f.food.aliases ?? '')
              .split('、')
              .any((a) => normalizeForSearch(a).contains(word)); // 別名に含まれる
          final viaTable = origins.any(
            (o) =>
                (o.$3 == null || o.$3 == f.food.category) &&
                tokens.any(o.$1.contains),
          );
          final combo = f.food.name.contains(legitCombos[word] ?? '\u0000');
          if (!literal && !inAlias && !viaTable && !combo) {
            unexpected.add('「$word」に「${f.food.name}」');
          }
        }
      }
      expect(unexpected, isEmpty, reason: '対応表と関係なく当たった食品: $unexpected');
    });
  });

  group('4. 除外リスト・語をまたぐ一致', () {
    test('短い語・漢字の語で検索しても、名前や別名にたまたま含まれる別の食品は出ない', () {
      // (検索語, 出てはいけない食品名の一部, 理由)
      const mustNotHit = <(String, String, String)>[
        // ひらがなの短い語: 別の食品の名前の一部
        ('いか', 'すいか', 'スイカ'),
        ('いか', 'いかなご', '別の魚'),
        ('いか', 'かわらせんべい', '語をまたぐ偶然の一致(せんべい|かわら)'),
        ('たい', 'タイム', 'ハーブ'),
        ('たい', 'たいせいようさけ', '鮭'),
        ('たい', 'たいせいようさば', '鯖'),
        ('たい', 'たいらがい', '貝'),
        ('たら', 'たらのめ', '山菜'),
        ('たら', 'たらばがに', '蟹'),
        ('ぶり', 'とんぶり', '植物'),
        ('ぶり', 'ブリットル', '菓子'),
        ('くり', 'クリーム', 'クリーム'),
        ('もも', 'すもも', '李'),
        ('もも', 'やまもも', '別の果物'),
        ('ねぎ', 'たまねぎ', '玉ねぎ'),
        ('ごま', 'えごま', '荏胡麻'),
        ('ごま', 'ごまさば', '魚'),
        ('うど', 'うどん', 'めん'),
        ('のり', '菊のり', '食用菊'),
        ('ます', 'かます', '別の魚'),
        ('ます', 'マスカルポーネ', 'チーズ'),
        ('ちくわ', 'ちくわぶ', '小麦のたんぱく'),
        ('バター', 'ピーナッツバター', 'ピーナッツ'),
        ('バター', 'バタースコッチ', '菓子'),
        ('にんじん', 'つるにんじん', '別の植物'),
        ('ぶどう', 'ぶどう糖', '糖'),
        ('ぶどう', 'うみぶどう', '海藻'),
        ('かた', 'かたくちいわし', '鰯'),
        ('ロース', 'ローストビーフ', '料理'),
        ('パン', 'パン酵母', '酵母'),
        ('さめ', 'はるさめ', '春雨'),
        ('しお', '塩辛', '塩辛'),
        ('しお', '塩昆布', '塩昆布'),
        ('げんまい', '玄米茶', 'お茶'),
        ('なっとう', '甘納豆', '菓子'),
        // 別名(成分表のaliasの語)に含まれる
        ('いか', 'フライビーンズ', '別名「いかり豆」'),
        ('えび', 'ひのな', '別名「えびな」'),
        ('あじ', 'ふじまめ', '別名「あじまめ」'),
        ('ごま', '田作り', '別名「ごまめ」'),
        ('つな', 'このしろ', '別名「つなし」'),
        ('たまご', 'ボーロ', '別名「たまごボーロ」'),
        // 漢字の語・対応表の表記
        ('烏賊', 'すいか', 'スイカ'),
        ('烏賊', 'いかなご', '別の魚'),
        ('鯖', 'キャッサバ', 'いも'),
        ('牛', 'ごぼう', '牛蒡'),
        ('牛', 'じか', '鹿肉'),
        ('豚', 'まふぐ', '河豚'),
        ('羊', 'ようかん', '羊羹'),
        ('馬', 'じゃがいも', '馬鈴薯'),
        ('鹿', 'ひじき', '鹿尾菜'),
        ('桃', 'くるみ', '胡桃'),
        ('杏', 'ぎんなん', '銀杏'),
        ('梨', 'かりん', '花梨'),
        ('黍', 'とうもろこし', '玉蜀黍'),
        ('葱', 'たまねぎ', '玉葱'),
        ('韮', 'らっきょう', '辣韮'),
        ('米', 'めんま', '語をまたぐ偶然の一致(たけのこ|めんま)'),
        ('鱈', 'ぎんだら', '銀鱈は別の魚'),
        ('鰻', 'やつめうなぎ', '八目鰻は別の魚'),
        ('辛子', 'とうがらし', '唐辛子'),
        ('胡麻', 'えごま', '荏胡麻'),
        ('胡麻', 'ごまさば', '魚'),
        ('納豆', '甘納豆', '菓子'),
        // 「肉」を外す処理・長いひらがなを分ける処理で、別の食品に当たらない
        ('鶏肉', '鶏卵', '1文字だけ残して当たる'),
        ('牛肉', 'ごぼう', '1文字だけ残して当たる'),
        ('豚肉', 'まふぐ', '1文字だけ残して当たる'),
        ('挽き肉', 'そば粉', '「挽き」だけ残して当たる'),
        ('もも肉', 'もも 白肉種', '「肉」を外した「もも」が、果物の桃に当たる'),
        ('こむぎこ', 'コッペパン', '「こむぎ」+「こ」に分けて当たる'),
        ('ぎゅうにゅう', '和牛肉', '別々の語の一部をつなげて当たる'),
      ];
      final wrong = [
        for (final (word, part, why) in mustNotHit)
          if (hitNames(word).any((n) => n.contains(part)))
            '「$word」に「$part」が出る($why)',
      ];
      expect(wrong, isEmpty, reason: wrong.join('\n'));
    });

    test('除外リストで外しても、本物の食品は出る', () {
      // (検索語, 出るべき食品名の一部)
      const mustHit = <(String, String)>[
        ('いか', 'いか類'),
        ('いか', 'するめいか'),
        ('ねぎ', '根深ねぎ'),
        ('くり', 'くり類'),
        ('たい', 'まだい'),
        ('たら', 'まだら'),
        ('ぶり', 'ぶり'),
        ('バター', '有塩バター'),
        ('ちくわ', '焼き竹輪'),
        ('のり', 'あまのり'),
        ('うど', 'やまうど'),
        ('ごま', 'ごま油'),
        ('しお', '食塩'),
        ('げんまい', '玄米'),
        ('なっとう', '糸引き納豆'),
        ('あまなっとう', '甘納豆'), // 甘納豆は、「なっとう」ではなく「あまなっとう」で出る
        ('鯖', 'さば類'),
        ('牛', '和牛肉'),
        ('米', 'こめ'),
        ('鶏肉', 'にわとり'),
        ('牛肉', 'うし'),
        ('豚肉', 'ぶた'),
        ('ぎゅうにゅう', '普通牛乳'),
        ('辛子', 'からし'),
        ('鱈', 'まだら'),
        ('鰻', 'うなぎ'),
        ('胡麻', 'ごま油'),
        ('挽き肉', 'ひき肉'),
        ('こむぎこ', '小麦粉'),
      ];
      final missing = [
        for (final (word, part) in mustHit)
          if (!hitNames(word).any((n) => n.contains(part)))
            '「$word」で「$part」が出ない',
      ];
      expect(missing, isEmpty, reason: missing.join('\n'));
    });

    test('「豆腐」は豆腐だけ、「油揚げ」は豆腐の油揚げだけ。分類名の語や、即席めんの油揚げには当たらない', () {
      // 「豆腐・油揚げ類」は、豆腐と油揚げをまとめた分類名。この語だけに当たって出てはいけない。
      const groupToken = '豆腐油揚げ類';
      bool hasOtherToken(String name, bool Function(String) test) =>
          _tokensOf(name).where((t) => t != groupToken).any(test);

      final tofu = hitNames('豆腐');
      expect(tofu, isNotEmpty);
      expect(
        tofu.where((n) => !hasOtherToken(n, (t) => t.contains('豆腐'))),
        isEmpty,
        reason: '豆腐ではないのに「豆腐」で出た食品',
      );
      expect(tofu.any((n) => n.contains('木綿豆腐')), isTrue);

      final aburaage = repo.searchFoods(foods, '油揚げ', limit: 5000).foods;
      expect(aburaage, isNotEmpty);
      expect(
        aburaage.every((f) => f.food.category == '豆類'),
        isTrue,
        reason: '即席めん(穀類)の「油揚げ」が混ざっている',
      );
      expect(
        aburaage.where(
          (f) => !hasOtherToken(f.food.name, (t) => t.contains('油揚げ')),
        ),
        isEmpty,
        reason: '油揚げではないのに「油揚げ」で出た食品(豆腐など)',
      );
    });

    test('漢字の表記でも、別の食品群の食品に当たらない(鯛は魚介類だけ、柿と牡蠣の区別など)', () {
      const expectedGroups = {
        '鯛': {'魚介類'},
        '鱈': {'魚介類'},
        '鰤': {'魚介類'},
        '鯉': {'魚介類'},
        '牡蠣': {'魚介類'},
        '蟹': {'魚介類'},
        '蛸': {'魚介類'},
        '柿': {'果実類'},
        '梨': {'果実類'},
        '葡萄': {'果実類'},
        '桃': {'果実類'},
        '苺': {'果実類', '菓子類'}, // 「ショートケーキ いちご」は、名前にいちごを含むので正しく当たる
        '蕪': {'野菜類'},
        '栗': {'種実類'},
      };
      for (final MapEntry(key: word, value: groups) in expectedGroups.entries) {
        final hits = repo.searchFoods(foods, word, limit: 500).foods;
        expect(hits, isNotEmpty, reason: '$word が見つからない');
        final wrong = [
          for (final f in hits)
            if (!groups.contains(f.food.category))
              '${f.food.name}(${f.food.category})',
        ];
        expect(wrong, isEmpty, reason: '「$word」に、$groups 以外の食品が当たっている: $wrong');
      }
    });

    test('かきは、牡蠣と柿を食品群で区別する', () {
      List<String?> categories(String word) => [
        for (final f in repo.searchFoods(foods, word, limit: 100).foods)
          f.food.category,
      ];
      expect(categories('牡蠣').toSet(), {'魚介類'});
      expect(categories('柿').toSet(), {'果実類'});
      // ひらがなの「かき」は、どちらも出る。
      expect(categories('かき').toSet(), containsAll(['魚介類', '果実類']));
    });
  });

  test('保存済みの検索キーを作り直すと、漢字の表記でも見つかるようになる(アップデート時の処理)', () async {
    // 古い版で取り込んだ状態を再現する: 検索キーを「名前をそのまま」にしておく。
    // (2,500件を1件ずつ更新すると約10秒かかるので、1回の命令でまとめて更新する)
    await db.customStatement('UPDATE foods SET search_key = name');
    final stale = await repo.loadSearchableFoods();
    expect(repo.searchFoods(stale, '枝豆').total, 0);

    await db.rebuildSearchKeys();

    final rebuilt = await repo.loadSearchableFoods();
    expect(repo.searchFoods(rebuilt, '枝豆').total, 3);
    expect(repo.searchFoods(rebuilt, '鶏むね').total, greaterThan(0)); // 既存の同義語も効く
  });
}
