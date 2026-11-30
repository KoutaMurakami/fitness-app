import 'dart:io';

import 'package:drift/native.dart' show NativeDatabase;

import 'package:fitness_app/data/food_search.dart';
import 'package:fitness_app/data/meal_repository.dart';
import 'package:fitness_app/database/app_database.dart';

// テスト用に、本番と同じ食品データ(assets/data/foods_mext2023.json)を取り込む。
// flutter test は app/ フォルダを基準に動くので、相対パスで読める。
// アセットの仕組み(rootBundle)を使わずファイルを直接読むため、
// ウィジェットを使わない単体テストからも呼べる。
Future<void> importTestFoods(AppDatabase db) async {
  final json = File(foodsAssetPath).readAsStringSync();
  await db.importFoodsIfNeeded(json);
}

// 食品データを取り込み済みのDBの「ひな型」(SQLiteファイル)。
//
// 食品データ(約2,500品目)の取り込みは、1回で約2.5秒かかる。これをテスト1件ごとに
// やり直すと、テストの待ち時間の大半になっていた。そこで、ファイルごとに1回だけ取り込んだ
// ひな型を作り、テストごとに、そのコピーを開く。コピーはテストごとに別のファイルなので、
// 記録の追加などをしても、ほかのテストには影響しない(これまでの「テストごとに空のDBから始める」と同じ)。
//
// 使い方(テストファイルの main の中):
//   late FoodsDbTemplate template;
//   setUpAll(() async => template = await FoodsDbTemplate.create());
//   tearDownAll(() => template.dispose());
//   ...  final db = template.open();   // テストごとに、取り込み済みの新しいDB
class FoodsDbTemplate {
  FoodsDbTemplate._(this._dir, this._template);

  final Directory _dir;
  final File _template;
  var _copies = 0;

  static Future<FoodsDbTemplate> create() async {
    final dir = await Directory.systemTemp.createTemp('foods_template_');
    final file = File('${dir.path}${Platform.pathSeparator}template.sqlite');
    final db = AppDatabase.forTestingWith(NativeDatabase(file));
    await importTestFoods(db);
    await db.close();
    return FoodsDbTemplate._(dir, file);
  }

  // ひな型のコピーを開く。閉じる(close)のは、呼び出した側の役目。
  AppDatabase open() {
    final copy = File(
      '${_dir.path}${Platform.pathSeparator}copy_${_copies++}.sqlite',
    );
    _template.copySync(copy.path);
    return AppDatabase.forTestingWith(NativeDatabase(copy));
  }

  // 作ったファイルを消す。消せなくても(他のプロセスが開いている等)、テストの結果には関係しない。
  Future<void> dispose() async {
    try {
      await _dir.delete(recursive: true);
    } on FileSystemException {
      // 一時フォルダなので、残っても問題ない。
    }
  }
}

// 検索語で、1件でも当たる食品があるか(「見つかるか」だけを確かめたい時用)。
//
// MealRepository.searchFoods と同じ判定(searchTerms + matchesSearchKey)を使うので、
// 「searchFoods の結果が1件以上」と同じ答えになる。違うのは、最初の1件が見つかった時点で止めて、
// 並べ替えや件数の集計をしないこと。約400語を確かめる時に、約2倍速くなる。
bool anyFoodMatches(List<FoodInfo> foods, String word) {
  final terms = searchTerms(word);
  if (terms.isEmpty) return false;
  return foods.any((f) => matchesSearchKey(f.food.searchKey, terms));
}

// 食品番号(成分表の5桁の番号)で食品を探す。
FoodInfo foodByCode(List<FoodInfo> foods, String code) =>
    foods.firstWhere((f) => f.food.sourceCode == code);

// よく使う食品の番号(日本食品標準成分表(八訂)増補2023年)。
const codeEgg = '12004'; // 鶏卵 全卵 生
const codeMilk = '13003'; // 普通牛乳
const codeNatto = '04046'; // だいず 納豆類 糸引き納豆
const codeRice = '01088'; // こめ 水稲めし 精白米 うるち米
const codeChickenBreast = '11288'; // にわとり 若どり むね 皮なし 焼き
const codeChickenBreastRaw = '11220'; // にわとり 若どり むね 皮なし 生
