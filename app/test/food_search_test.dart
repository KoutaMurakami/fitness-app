// 食品検索の部品(正規化・検索キー・一致判定)のユニットテスト。
// DBも画面も使わない、文字列だけの処理なので素早く確認できる。

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/food_search.dart';

void main() {
  group('normalizeForSearch', () {
    test('カタカナをひらがなにそろえる', () {
      expect(normalizeForSearch('ヨーグルト'), normalizeForSearch('よーぐると'));
    });

    test('全角の英数字を半角にし、小文字にそろえる', () {
      expect(normalizeForSearch('ＡＢＣ１２３'), 'abc123');
    });

    test('空白・中黒・括弧などの区切りを取り除く', () {
      expect(normalizeForSearch('さけ・ます類 （生）'), 'さけます類生');
    });
  });

  group('検索キーと一致判定', () {
    final chicken = buildSearchKey('にわとり 若どり むね 皮なし 生');
    final rice = buildSearchKey('こめ 水稲めし 精白米 うるち米');

    bool hit(String key, String query) =>
        matchesSearchKey(key, searchTerms(query));

    test('成分表の表記そのままで一致する', () {
      expect(hit(chicken, 'にわとり むね'), isTrue);
      expect(hit(chicken, 'むね'), isTrue);
    });

    test('日常の呼び方(同義語)で一致する', () {
      expect(hit(chicken, '鶏むね'), isTrue);
      expect(hit(chicken, 'とりむね'), isTrue);
      expect(hit(chicken, 'チキン'), isTrue);
      expect(hit(rice, 'ごはん'), isTrue);
      expect(hit(rice, 'ご飯'), isTrue);
      expect(hit(rice, '白米'), isTrue);
    });

    test('空白区切りの語は、すべて満たす時だけ一致する(AND)', () {
      expect(hit(chicken, '鶏 むね 皮なし'), isTrue);
      expect(hit(chicken, '鶏 もも'), isFalse);
    });

    test('関係ない語・空の検索は一致しない', () {
      expect(hit(chicken, 'ぶた'), isFalse);
      expect(hit(chicken, ''), isFalse);
    });

    test('語は名前の中に「順番どおり」に含まれている必要がある', () {
      // "むね鶏" は、名前の中で 鶏 の後に むね が来る並びではないので一致しない。
      expect(hit(chicken, 'むね鶏'), isFalse);
    });

    test('別名でも一致する', () {
      final oat = buildSearchKey('えんばく オートミール', aliases: ['オート', 'オーツ']);
      expect(hit(oat, 'オーツ'), isTrue);
    });

    test('調理法を先に言っても一致する(ゆで卵・焼き鮭。成分表は調理法が最後)', () {
      final boiledEgg = buildSearchKey('鶏卵 全卵 ゆで');
      final rawEgg = buildSearchKey('鶏卵 全卵 生');
      final grilledSalmon = buildSearchKey('さけ・ます類 しろさけ 焼き');

      expect(hit(boiledEgg, 'ゆで卵'), isTrue);
      expect(hit(boiledEgg, 'ゆでたまご'), isTrue);
      expect(hit(boiledEgg, 'ゆで 卵'), isTrue); // 空白で分けた従来の探し方も、そのまま使える
      expect(hit(grilledSalmon, '焼き鮭'), isTrue);

      // 調理法が違う食品は一致しない。
      expect(hit(rawEgg, 'ゆで卵'), isFalse);
      expect(hit(boiledEgg, '焼き卵'), isFalse);
    });

    test('「茹で卵」のように、調理法を漢字で書いても一致する', () {
      final boiledEgg = buildSearchKey('鶏卵 全卵 ゆで');
      expect(hit(boiledEgg, '茹で卵'), isTrue);
    });

    test('成分表がひらがなで書く食品は、漢字で入力しても一致する(枝豆・白菜・鯛)', () {
      final edamame = buildSearchKey('えだまめ 生', category: '野菜類');
      final hakusai = buildSearchKey('はくさい 結球葉 生', category: '野菜類');
      final madai = buildSearchKey('たい類 まだい 養殖 生', category: '魚介類');
      expect(hit(edamame, '枝豆'), isTrue);
      expect(hit(edamame, 'えだまめ'), isTrue); // ひらがなは、これまでどおり
      expect(hit(hakusai, '白菜'), isTrue);
      expect(hit(madai, '鯛'), isTrue);
      expect(hit(madai, '真鯛'), isTrue);
    });

    test('短い名前は、名前の一部ではなく「区切りごと」に判定するので、別の食品に当たらない', () {
      // 「食パン リーンタイプ」の「たい」は、「たい(鯛)」ではない。
      final bread = buildSearchKey('こむぎ パン類 食パン リーンタイプ', category: '穀類');
      final sweetPotato = buildSearchKey(
        'さつまいも類 さつまいも 塊根 皮なし 蒸し',
        category: 'いも及びでん粉類',
      );
      expect(hit(bread, '鯛'), isFalse);
      expect(hit(sweetPotato, '梨'), isFalse);
    });

    test('同じ名前でも、食品群で区別する(かき = 牡蠣と柿)', () {
      final oyster = buildSearchKey('かき 養殖 生', category: '魚介類');
      final persimmon = buildSearchKey('かき 甘がき 生', category: '果実類');
      expect(hit(oyster, '牡蠣'), isTrue);
      expect(hit(oyster, '柿'), isFalse);
      expect(hit(persimmon, '柿'), isTrue);
      expect(hit(persimmon, '牡蠣'), isFalse);
      expect(hit(oyster, 'かき'), isTrue);
      expect(hit(persimmon, 'かき'), isTrue);
    });

    test('同義語と漢字の表記を組み合わせても一致する(鶏レバー)', () {
      final liver = buildSearchKey('にわとり 肝臓 生', category: '肉類');
      expect(hit(liver, 'レバー'), isTrue);
      expect(hit(liver, '鶏レバー'), isTrue);
      expect(hit(liver, 'とりレバー'), isTrue);
    });

    test('「鶏むね肉」の「肉」を付けても一致する(成分表は部位に「肉」を付けない)', () {
      // 「肉」を外して探すのは、肉類の食品だけ(食品群を指定して検索キーを作る)。
      final meat = buildSearchKey('にわとり 若どり むね 皮なし 生', category: '肉類');
      expect(hit(meat, '鶏むね肉'), isTrue);
      expect(hit(meat, 'とりむね肉'), isTrue);
      expect(hit(meat, 'むね肉'), isTrue);
      expect(hit(meat, '鶏もも肉'), isFalse); // 部位が違えば一致しない
    });

    test('調理法の言葉だけ・調理法が先頭でない言い方は、これまでどおり', () {
      final boiledEgg = buildSearchKey('鶏卵 全卵 ゆで');
      expect(hit(boiledEgg, 'ゆで'), isTrue);
      expect(hit(boiledEgg, '卵ゆで'), isTrue);
      expect(hit(chicken, 'ゆで'), isFalse);
    });
  });

  group('検索のルール(語単位の一致・短い語・別名・除外リスト・食品群)', () {
    bool hit(String key, String query) =>
        matchesSearchKey(key, searchTerms(query));

    test('語をまたぐ偶然の一致をしない(「せんべい」と「かわら」の間の「いか」)', () {
      final key = buildSearchKey('小麦粉せんべい かわらせんべい');
      expect(hit(key, 'いか'), isFalse);
      expect(hit(key, 'かわら'), isTrue);
    });

    test('2文字の語は、語の先頭か末尾に当たる時だけ(「たい」が「リーンタイプ」に当たらない)', () {
      final bread = buildSearchKey('こむぎ パン類 食パン リーンタイプ');
      final seabream = buildSearchKey('たい類 まだい 養殖 生');
      expect(hit(bread, 'たい'), isFalse);
      expect(hit(seabream, 'たい'), isTrue); // 「たい類」の先頭
      expect(hit(seabream, 'まだい'), isTrue);
      expect(hit(seabream, 'だい'), isTrue); // 「まだい」の末尾
    });

    test('1文字の漢字は、語まるごと一致だけ(「牛」が「牛蒡」に当たらない)', () {
      final burdock = buildSearchKey('ごぼう類 ごぼう 根 生');
      final beef = buildSearchKey('うし 和牛肉 もも 赤肉 生');
      expect(hit(burdock, '牛蒡'), isTrue);
      expect(hit(burdock, '牛'), isFalse);
      expect(hit(beef, '牛'), isTrue);
    });

    test('別名は、短い語では、別名と完全に同じ時だけ一致する', () {
      final key = buildSearchKey('たいらがい 貝柱 生', aliases: ['たいらぎ(標準和名)']);
      expect(hit(key, 'たい'), isFalse); // 別名の先頭に当たるだけでは一致しない
      expect(hit(key, 'たいらぎ'), isTrue); // 3文字以上は、別名でも探せる
    });

    test('除外リストの語は、一致として数えない(「いか」で「すいか」が出ない)', () {
      final watermelon = buildSearchKey('すいか 赤肉種 生');
      final squid = buildSearchKey('いか類 するめいか 生');
      expect(hit(watermelon, 'いか'), isFalse);
      expect(hit(watermelon, 'すいか'), isTrue);
      expect(hit(watermelon, '西瓜'), isTrue);
      expect(hit(squid, 'いか'), isTrue);
      expect(hit(squid, '烏賊'), isTrue);
      expect(hit(watermelon, '烏賊'), isFalse);
    });

    test('除外した語を置き換えた表記も、一緒に外れる(「たらの芽」)', () {
      final key = buildSearchKey('たらのめ 若芽 生');
      expect(hit(key, 'たら'), isFalse);
      expect(hit(key, 'たらの芽'), isTrue);
    });

    test('食品群を条件にした除外(即席めんの「油揚げ」は外し、豆腐の油揚げは残す)', () {
      final noodle = buildSearchKey('即席中華めん 油揚げ 乾', category: '穀類');
      final tofu = buildSearchKey('だいず 豆腐・油揚げ類 油揚げ 生', category: '豆類');
      expect(hit(noodle, '油揚げ'), isFalse);
      expect(hit(tofu, '油揚げ'), isTrue);
      expect(hit(tofu, 'あぶらあげ'), isTrue); // 読みは、豆腐の油揚げだけ
      expect(hit(noodle, 'あぶらあげ'), isFalse);
    });

    test('分類名の語には当たらない(「豆腐・油揚げ類」は、豆腐でも油揚げでもない)', () {
      final aburaage = buildSearchKey('だいず 豆腐・油揚げ類 油揚げ 生', category: '豆類');
      expect(hit(aburaage, '豆腐'), isFalse); // 油揚げは「豆腐」の検索には出ない
    });

    test('語まるごとを順に並べ、最後だけ語の先頭に当たればよい(「鶏むね」「鶏むね皮」)', () {
      final chicken = buildSearchKey('にわとり 若どり むね 皮なし 生', category: '肉類');
      expect(hit(chicken, '鶏むね'), isTrue);
      expect(hit(chicken, '鶏むね皮'), isTrue); // 最後の「皮」(漢字1文字)は「皮なし」の先頭
      expect(hit(chicken, '鶏む'), isFalse); // 最後がひらがな1文字だけの形は、偶然の一致を防ぐため認めない
      expect(hit(chicken, 'にわとり若どりむね'), isTrue); // 語ごとに区切らずに続けて入力してもよい
    });

    test('1文字のひらがなだけ余る分け方は認めない(「こむぎこ」が「こむぎ」+「こ(っぺぱん)」に当たらない)', () {
      final bread = buildSearchKey('こむぎ パン類 コッペパン');
      expect(hit(bread, 'こむぎ'), isTrue);
      expect(hit(bread, 'こむぎこ'), isFalse);
    });

    test('「肉」を外して探すのは、2文字以下しか残らない場合は行わない', () {
      final eggKey = buildSearchKey('鶏卵 全卵 生');
      final chicken = buildSearchKey('にわとり 若どり むね 皮なし 焼き', category: '肉類');
      expect(hit(eggKey, '鶏肉'), isFalse); // 「鶏」だけ残して、鶏卵に当たらない
      expect(hit(chicken, '鶏肉'), isTrue); // 鶏肉は、にわとりの別表記として探せる
      expect(hit(chicken, 'むね肉'), isTrue); // 部位の短い語(むね・もも…)だけは例外
      expect(hit(chicken, 'もも肉'), isFalse);
    });

    test('「もも肉」の「肉」を外して探すのは、肉類だけ(果物の桃に当たらない)', () {
      final thigh = buildSearchKey('にわとり 若どり もも 皮なし 焼き', category: '肉類');
      final peach = buildSearchKey('もも 白肉種 生', category: '果実類');
      expect(hit(thigh, 'もも肉'), isTrue);
      expect(hit(peach, 'もも肉'), isFalse);
      expect(hit(peach, 'もも'), isTrue); // 「もも」そのものは、桃も出る
    });

    test('別名は、3文字以上でも、先頭か末尾に当たる時だけ(注記の途中には当たらない)', () {
      final key = buildSearchKey(
        '魚醤油 いしる',
        aliases: ['原材料がいかの場合はいしり', 'しこいわし'],
      );
      expect(hit(key, 'がいかの'), isFalse); // 注記の途中
      expect(hit(key, 'いしり'), isTrue); // 末尾
      expect(hit(key, 'いわし'), isTrue); // 別名「しこいわし」の末尾
      expect(hit(key, 'しこいわし'), isTrue); // 完全一致
    });

    test('検索キーの作り直し(作り方を変えた後)でも、同じ名前から同じキーができる', () {
      expect(
        buildSearchKey('えだまめ 生', category: '野菜類'),
        buildSearchKey('えだまめ 生', category: '野菜類'),
      );
    });
  });

  test('名前の先頭で一致するものが、そうでないものより上に来る', () {
    final a = buildSearchKey('ヨーグルト 全脂無糖');
    final b = buildSearchKey('だいず 豆乳 ヨーグルト風');
    final terms = searchTerms('よーぐると');
    expect(
      searchRank(a, 'ヨーグルト 全脂無糖', terms),
      lessThan(searchRank(b, 'だいず 豆乳 ヨーグルト風', terms)),
    );
  });
}
