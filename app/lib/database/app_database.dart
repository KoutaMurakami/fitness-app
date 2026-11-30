import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'exercise_seed.dart';
import '../data/food_search.dart';

part 'app_database.g.dart';

// 食品データ(成分表を加工したJSON)のアセットのパス。pubspec.yaml の assets と一致させる。
const foodsAssetPath = 'assets/data/foods_mext2023.json';

// --- テーブル定義 ---
//
// Driftでは、テーブルを「Dartのクラス」として定義する。
// `Table` を継承したクラスの各ゲッター(get〜)が、そのままSQLの列(カラム)になる。
// これは docs/db-schema-draft.md の `body_measurements` テーブル設計に対応している。
//
// なぜ最初にこのテーブルから作るか:
// 体重・体脂肪率・筋肉量を記録するだけのシンプルな構造なので、
// 「画面 → DB保存 → 一覧表示」という一連の流れを最短で確認できるため。
// (docs/tech-stack-and-conventions.md で決めた「コードを学習教材として残す」方針に沿って、
//  あえて一番シンプルなテーブルから着手している)
class BodyMeasurements extends Table {
  // 主キー。autoIncrement() を付けると、保存するたびに自動で連番が振られる。
  IntColumn get id => integer().autoIncrement()();

  // 測定した日時。DateTime型で持たせておくと、後で「日付順に並べる」
  // 「期間で絞り込む」といった操作がしやすくなる。
  DateTimeColumn get measuredAt => dateTime()();

  // 体重(kg)。real() は小数を含む数値(浮動小数点数)を表す。
  RealColumn get weightKg => real()();

  // 体脂肪率(%)。nullable() にしているのは、体重だけ記録したい日にも
  // 対応できるようにするため(要件定義上、体脂肪率は必須項目ではない)。
  RealColumn get bodyFatPct => real().nullable()();

  // 筋肉量(kg)。こちらも同様に任意入力。
  RealColumn get muscleMassKg => real().nullable()();
}

// --- 筋トレ記録まわりのテーブル ---
//
// docs/db-schema-draft.md の「1. 筋トレ記録」セクションに対応。
// まだ認証(Supabase)を実装していないフェーズなので、BodyMeasurements と同様に
// user_id は持たせていない(1台 = 1ユーザー前提のローカルDBとして扱う)。
// 認証を実装するタイミングで、各テーブルに userId を追加するマイグレーションを行う想定。

// 種目マスタ。
// 初期データは database/exercise_seed.dart から投入する(起動時に空なら流し込む方式)。
class Exercises extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get name => text()();

  // 部位。種目選択画面の部位チップ(すべて/胸/背中/脚/肩/腕/体幹)に合わせた分類。
  // docs/design/README.md の「種目選択」画面の仕様に準拠。
  TextColumn get bodyPart => text()();

  // ユーザーが「リストにない種目を手入力する」から追加した独自種目かどうか。
  // trueの種目は検索結果の末尾に出す、などの扱い分けに使う想定。
  BoolColumn get isCustom => boolean().withDefault(const Constant(false))();
}

// 1回のトレーニングセッション(「開始」〜「終了」の単位)。
class WorkoutSessions extends Table {
  IntColumn get id => integer().autoIncrement()();

  DateTimeColumn get startedAt => dateTime()();

  // 終了していないセッション(中断中)は null のまま。
  DateTimeColumn get endedAt => dateTime().nullable()();

  // 'completed'(最後までやり切った) / 'aborted'(途中で終了した)。
  // endedAt がセットされて初めて意味を持つ値なので nullable にしている。
  TextColumn get status => text().nullable()();
}

// セットの「まとまり」。
//
// 通常セットも含めて全部このテーブルで管理する。理由は
// docs/db-schema-draft.md の相談ポイント①に書いた通りで、
// ドロップセット/ジャイアントセットのような複雑な構成を
// 「グループ化」という共通の仕組みで表現するため。
// groupType を増やすだけで新しいセット形式に対応できる。
class WorkoutSetGroups extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get sessionId => integer().references(WorkoutSessions, #id)();

  // normal / drop_set / pyramid_set / giant_set / super_set
  TextColumn get groupType => text().withDefault(const Constant('normal'))();

  IntColumn get orderInSession => integer()();
}

// 実際に行った1セット。
class WorkoutSets extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get groupId => integer().references(WorkoutSetGroups, #id)();

  IntColumn get exerciseId => integer().references(Exercises, #id)();

  IntColumn get orderInGroup => integer()();

  RealColumn get weightKg => real()();

  IntColumn get reps => integer()();

  IntColumn get restSeconds => integer().nullable()();

  // 完了チェック(セット記録画面の✓)。ドラフトのdb設計には無かった列だが、
  // 「未完了/完了」をUI・DB双方で扱うために実装上必要になったため追加。
  BoolColumn get isDone => boolean().withDefault(const Constant(false))();
}

// 補助レップ(フォーストレップ)の記録。
//
// 補助ありのセットは一部だけなので、全セットに毎回NULL列を持たせるより
// 「補助があったセットだけ1行追加する」設計にした
// (docs/db-schema-draft.md の補足を参照)。
class WorkoutSetAssists extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get setId => integer().references(WorkoutSets, #id)();

  // 'part'(最後の数回だけ補助) / 'full'(セット全体を補助)
  TextColumn get scope => text()();

  // scope='part' の時だけ使う、補助してもらった回数。
  IntColumn get assistedReps => integer().nullable()();

  // 'partner' / 'trainer' / 'self'(セルフ・片手補助)
  TextColumn get assistedBy => text()();

  TextColumn get memo => text().nullable()();
}

// マイトレリスト(よく使う種目の組み合わせ)。
class MyTrainingLists extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get name => text()();
}

// マイトレリストの中身(1種目ごとの行)。
class MyTrainingListItems extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get listId => integer().references(MyTrainingLists, #id)();

  IntColumn get exerciseId => integer().references(Exercises, #id)();

  IntColumn get targetSets => integer()();

  // "6–10" のような範囲表記も扱えるよう、数値ではなく文字列で持たせる。
  TextColumn get targetReps => text()();

  IntColumn get orderIndex => integer()();

  // この種目をどのセット形式で行うか。マイトレ編集画面で変更できる。
  TextColumn get setType => text().withDefault(const Constant('ストレート'))();
}

// --- 基本情報(プロフィール)・分割法のテーブル ---
//
// docs/db-schema-draft.md の「0. 認証・ユーザー」セクションに対応。
// まだ認証機能が無いので、このテーブルは常に1行だけ(id=1)を使い回す
// 「アプリ全体でただ1人のユーザー」を表す行として扱う。

// 分割法(例: PPL、上下2分割など)。
class TrainingSplits extends Table {
  IntColumn get id => integer().autoIncrement()();

  // '全身法' / '上下2分割' / 'PPL' / '4分割' / '5分割' / 'カスタム'
  TextColumn get preset => text()();
}

// 分割法の中の1日(例: 「Day1 プッシュ」)。
class SplitDays extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get splitId => integer().references(TrainingSplits, #id)();

  IntColumn get orderIndex => integer()();

  // 空ならUI側で部位名を連結した表示名を作る(例:「胸・三頭」)。
  TextColumn get label => text().nullable()();
}

// 分割法の1日に割り当てる部位(複数選択できるため中間テーブルにしている)。
class SplitDayParts extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get splitDayId => integer().references(SplitDays, #id)();

  // 胸/背中/脚/肩/二頭/三頭/腹筋/臀部
  TextColumn get bodyPart => text()();
}

// 基礎代謝・TDEE・目標PFC計算に使う基本情報。
//
// docs/design/README.md の計算ロジック(calc())が「体重」「体脂肪率」「年齢」を
// プロフィール側の単純な入力値として扱っていたことに合わせて、
// bodyMeasurements(からだタブの時系列記録)とは別にこのテーブルで持つ。
// (db-schema-draft.md の方針変更メモを参照)
class Profiles extends Table {
  IntColumn get id => integer().autoIncrement()();

  // 'male' / 'female'
  TextColumn get sex => text().withDefault(const Constant('male'))();

  IntColumn get age => integer().nullable()();

  RealColumn get heightCm => real().nullable()();

  // 基礎代謝計算に使う「今の体重」。からだタブの最新記録を初期値として
  // 画面側で表示し、ここで上書きできるようにする想定。
  RealColumn get weightKg => real().nullable()();

  RealColumn get targetWeightKg => real().nullable()();

  // Katch-McArdle式を使うかどうかの分岐に使う。未入力ならMifflin-St Jeor式。
  RealColumn get bodyFatPct => real().nullable()();

  // low / light / mid / high / vhigh (活動係数 ×1.2〜×1.9)
  TextColumn get activityLevel => text().withDefault(const Constant('mid'))();

  // 減量 / 体型維持 / 筋肥大 / 筋力アップ
  TextColumn get goal => text().withDefault(const Constant('体型維持'))();

  // 初心者 / 中級 / 上級
  TextColumn get experienceLevel => text().withDefault(const Constant('初心者'))();

  IntColumn get weeklyFreq => integer().withDefault(const Constant(3))();

  IntColumn get activeSplitId =>
      integer().nullable().references(TrainingSplits, #id)();

  // メンテナンスカロリーを自動計算値ではなく実測値で上書きするか。
  BoolColumn get maintenanceManual =>
      boolean().withDefault(const Constant(false))();

  RealColumn get maintenanceKcalManual => real().nullable()();
}

// --- 食事管理まわりのテーブル ---
//
// docs/db-schema-draft.md の「2. 食事管理」に対応。
// 栄養素を「食品の列」ではなく別テーブル(栄養素マスタ)に分けているのは、
// 栄養素を後から増やす時にテーブル構造を変えずに済むようにするため(正規化)。

// 栄養素マスタ(例: kcal / たんぱく質 / カルシウム)。
class Nutrients extends Table {
  IntColumn get id => integer().autoIncrement()();

  // プログラム側から参照するための固定コード(kcal/p/f/c/ca/vc/fe/fib ...)。
  // 表示名や単位は変わっても、このコードは変えない。
  TextColumn get key => text().unique()();

  TextColumn get name => text()();

  TextColumn get unit => text()();
}

// 食品マスタ。
class Foods extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get name => text()();

  // 画面に出す「1食分」の目安表示(例: "1個 50g")と、そのグラム数。
  TextColumn get servingLabel => text()();

  RealColumn get servingG => real()();

  // データの出どころ。
  //  'mext2023' = 日本食品標準成分表(八訂)増補2023年
  //  'legacy'   = 以前の動作確認用データ(記録で使われていたものだけ残している)
  //  'custom'   = ユーザー独自入力(将来用)
  TextColumn get source => text().withDefault(const Constant('mext2023'))();

  // 出どころでの食品番号(成分表の5桁の食品番号)。取り込みの重複判定などに使う。
  TextColumn get sourceCode => text().nullable()();

  // 食品群(穀類、肉類、野菜類 など)。
  TextColumn get category => text().nullable()();

  // 成分表の「別名」(読点区切り)。
  TextColumn get aliases => text().nullable()();

  // 検索用のキー(正規化した名前・同義語の表記・別名)。data/food_search.dart で作る。
  TextColumn get searchKey => text().withDefault(const Constant(''))();
}

// 食品ごとの栄養素量(100gあたり)。
class FoodNutrients extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get foodId => integer().references(Foods, #id)();

  IntColumn get nutrientId => integer().references(Nutrients, #id)();

  RealColumn get amountPer100g => real()();
}

// 食事記録(1回の食事イベント)。朝昼夕の固定枠は持たず、食べた時刻だけを持つ。
class MealLogs extends Table {
  IntColumn get id => integer().autoIncrement()();

  DateTimeColumn get eatenAt => dateTime()();

  TextColumn get note => text().nullable()();
}

// 食事記録の中身(食べたもの1品ごと)。
class MealLogItems extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get mealLogId => integer().references(MealLogs, #id)();

  IntColumn get foodId => integer().references(Foods, #id)();

  RealColumn get quantityG => real()();
}

// 食事マイリスト(「朝の定番」「トレ後」のような定番セット)。
class MealLists extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get name => text()();
}

class MealListItems extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get listId => integer().references(MealLists, #id)();

  IntColumn get foodId => integer().references(Foods, #id)();

  RealColumn get quantityG => real()();

  IntColumn get orderIndex => integer()();
}

// --- 進捗写真 ---
//
// docs/db-schema-draft.md の `progress_photos` に対応。体の写真を、日付つきで時系列に残す。
// 写真そのもの(画像ファイル)はDBに入れず、アプリ専用のフォルダに保存して、
// DBにはそのファイル名だけを持つ(DBが重くなるのを避けるため)。
// user_id は、他のテーブルと同じく、認証を実装するまでは持たせない。
class ProgressPhotos extends Table {
  IntColumn get id => integer().autoIncrement()();

  // 撮影した日(利用者が決める)。時系列に並べる時の基準になる。
  DateTimeColumn get takenAt => dateTime()();

  // 写真の向き。'front'(正面) / 'side'(横) / 'back'(背中)
  TextColumn get pose => text().withDefault(const Constant('front'))();

  // 保存した画像のファイル名(フォルダ名は含めない。保存先のフォルダは端末ごとに変わりうるため)。
  TextColumn get fileName => text()();

  TextColumn get note => text().nullable()();
}

// --- データベース本体 ---
//
// @DriftDatabase アノテーションは「このテーブル一覧を使ったDBクラスを生成して」という
// コード生成ツール(build_runner)への指示。
// `dart run build_runner build` を実行すると、テーブル操作用のコード
// (一覧取得・追加・削除などのメソッド群)を書き出した `app_database.g.dart` が
// 自動生成される。このファイル自体には手を加えない(生成物のため)。
@DriftDatabase(
  tables: [
    BodyMeasurements,
    Exercises,
    WorkoutSessions,
    WorkoutSetGroups,
    WorkoutSets,
    WorkoutSetAssists,
    MyTrainingLists,
    MyTrainingListItems,
    TrainingSplits,
    SplitDays,
    SplitDayParts,
    Profiles,
    Nutrients,
    Foods,
    FoodNutrients,
    MealLogs,
    MealLogItems,
    MealLists,
    MealListItems,
    ProgressPhotos,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  // テスト専用のコンストラクタ。
  // ファイルを作らずメモリ上だけでSQLiteを動かすので、テストを実行しても
  // 端末の実データ(fitness_app.sqlite)に影響を与えない。
  AppDatabase.forTesting() : super(NativeDatabase.memory());

  // テスト専用。接続を指定して開く(実際のSQLiteファイルを作って、閉じて開き直す
  // =アップデート処理の確認、のため)。
  AppDatabase.forTestingWith(super.executor);

  // スキーマ(テーブル構造)のバージョン。
  // 将来テーブル構造を変更する時は、この数字を上げてマイグレーション処理を追加する。
  //
  // 1 → 2: 筋トレ記録一式(Exercises/WorkoutSessions/WorkoutSetGroups/WorkoutSets/
  //        WorkoutSetAssists/MyTrainingLists/MyTrainingListItems)を追加。
  // 2 → 3: 基本情報・分割法(Profiles/TrainingSplits/SplitDays/SplitDayParts)を追加。
  // 3 → 4: 食事管理(Nutrients/Foods/FoodNutrients/MealLogs/MealLogItems/
  //        MealLists/MealListItems)を追加。
  // 4 → 5: 食品を日本食品標準成分表(約2,500品目)に置き換えるため、foods に
  //        sourceCode/category/aliases/searchKey を追加。
  // 5 → 6: テーブル構造は変えず、検索キーの作り方(漢字の表記)を増やしたので、
  //        保存済みの食品の検索キーを作り直す(rebuildSearchKeys)。
  //        検索キーは取り込み時に保存する作りのため、作り方を変えたら、この番号を上げて作り直す。
  // 6 → 7: 進捗写真(ProgressPhotos)を追加。
  @override
  int get schemaVersion => 7;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      // アプリを初めて起動した端末では、全テーブルをこの時点のスキーマで作成する。
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      // 既にバージョン1(体重記録のみ)でアプリを使っていた場合、
      // 新しく追加したテーブルだけを作成する。
      if (from < 2) {
        await m.createTable(exercises);
        await m.createTable(workoutSessions);
        await m.createTable(workoutSetGroups);
        await m.createTable(workoutSets);
        await m.createTable(workoutSetAssists);
        await m.createTable(myTrainingLists);
        await m.createTable(myTrainingListItems);
      }
      if (from < 3) {
        await m.createTable(trainingSplits);
        await m.createTable(splitDays);
        await m.createTable(splitDayParts);
        await m.createTable(profiles);
      }
      if (from < 4) {
        await m.createTable(nutrients);
        await m.createTable(foods);
        await m.createTable(foodNutrients);
        await m.createTable(mealLogs);
        await m.createTable(mealLogItems);
        await m.createTable(mealLists);
        await m.createTable(mealListItems);
      }
      if (from < 5) {
        // 食品を日本食品標準成分表に置き換えるための列を追加する。
        await m.addColumn(foods, foods.sourceCode);
        await m.addColumn(foods, foods.category);
        await m.addColumn(foods, foods.aliases);
        await m.addColumn(foods, foods.searchKey);

        // 以前の動作確認用の食品を整理する(詳細は retireLegacyFoods を参照)。
        await retireLegacyFoods();
      }
      if (from < 6) {
        // 保存済みの食品の検索キーを、漢字の表記も探せる最新の作り方で作り直す。
        await rebuildSearchKeys();
      }
      if (from < 7) {
        // 進捗写真のテーブルを追加する(既存の記録には手を加えない)。
        await m.createTable(progressPhotos);
      }
    },
  );

  // 保存済みの全食品の検索キーを、今の作り方(同義語・漢字の表記・別名)で作り直す。
  //
  // 検索キーは食品の取り込み時に作って保存しているため、同義語などを増やしても、
  // すでに取り込み済みの端末の食品には反映されない。そのため、作り方を変えた時に、
  // アップデートの処理(onUpgrade)から呼ぶ。名前・別名・食品群は食品の行に保存してあるので、
  // 成分表のデータ(JSON)を読み直さなくても作り直せる。
  Future<void> rebuildSearchKeys() async {
    final rows = await select(foods).get();
    await batch((b) {
      for (final f in rows) {
        final aliases = (f.aliases ?? '')
            .split('、')
            .where((a) => a.isNotEmpty)
            .toList();
        b.update(
          foods,
          FoodsCompanion(
            searchKey: Value(
              buildSearchKey(f.name, aliases: aliases, category: f.category),
            ),
          ),
          where: (t) => t.id.equals(f.id),
        );
      }
    });
  }

  // 以前の動作確認用の食品('seed')を整理する。旧バージョンからの移行時に呼ぶ。
  //
  // 'seed' の食品は 'legacy' に印をつける。食事記録やマイリストで使われているものは、
  // 履歴が壊れないよう残す(検索には出さず、履歴の表示にだけ使う)。
  // どこからも使われていないものは、成分表の食品と重複して邪魔なので消す。
  Future<void> retireLegacyFoods() async {
    await customStatement(
      "UPDATE foods SET source = 'legacy' WHERE source = 'seed'",
    );
    const used =
        'SELECT food_id FROM meal_log_items '
        'UNION SELECT food_id FROM meal_list_items';
    await customStatement(
      'DELETE FROM food_nutrients WHERE food_id IN '
      "(SELECT id FROM foods WHERE source = 'legacy' AND id NOT IN ($used))",
    );
    await customStatement(
      "DELETE FROM foods WHERE source = 'legacy' AND id NOT IN ($used)",
    );
  }

  // 種目マスタ(Exercises)が空なら、初期データ(exercise_seed.dart)を流し込む。
  // アプリ起動時に毎回呼んでも、2回目以降は「空かどうか」のチェックだけで
  // 早期リターンするので実害はない。
  Future<void> seedExercisesIfEmpty() async {
    final count = await (select(exercises)..limit(1)).get();
    if (count.isNotEmpty) return;

    await batch((b) {
      b.insertAll(exercises, [
        for (final (name, bodyPart) in exerciseSeedData)
          ExercisesCompanion.insert(name: name, bodyPart: bodyPart),
      ]);
    });
  }

  // 食品マスタ(日本食品標準成分表)の取り込み。
  // assets/data/foods_mext2023.json の中身(文字列)を受け取って、DBに登録する。
  //
  // 2回目以降は「成分表の食品が入っているか」を見るだけで何もしない。
  // アセットの読み込みは呼び出し側(main.dart やテスト)に任せ、ここではデータの登録だけを
  // 担当している。DBクラスが Flutter のアセットの仕組みに依存しないようにするため。
  Future<void> importFoodsIfNeeded(String foodsJson) async {
    final existing =
        await (select(foods)
              ..where((t) => t.source.equals('mext2023'))
              ..limit(1))
            .get();
    if (existing.isNotEmpty) return;

    final data = jsonDecode(foodsJson) as Map<String, dynamic>;
    final nutrientDefs = (data['nutrients'] as List)
        .cast<Map<String, dynamic>>();
    final foodList = (data['foods'] as List).cast<Map<String, dynamic>>();

    // 約2,500品目 × 栄養素の登録を、途中で止まっても中途半端に残らないよう、
    // 1つのトランザクションにまとめている。
    await transaction(() async {
      // 1. 栄養素マスタ: まだ無い栄養素だけ追加する(以前の8種類はそのまま使う)。
      final idByKey = <String, int>{
        for (final n in await select(nutrients).get()) n.key: n.id,
      };
      for (final n in nutrientDefs) {
        final key = n['key'] as String;
        if (idByKey.containsKey(key)) continue;
        idByKey[key] = await into(nutrients).insert(
          NutrientsCompanion.insert(
            key: key,
            name: n['name'] as String,
            unit: n['unit'] as String,
          ),
        );
      }
      final keysInOrder = [for (final n in nutrientDefs) n['key'] as String];

      // 2. 食品
      await batch((b) {
        b.insertAll(foods, [for (final f in foodList) _foodCompanion(f)]);
      });

      // 3. 食品ごとの栄養素量(未測定の値は登録しない)。
      //    食品を登録した時の id が必要なので、食品番号 → id の対応を引き直す。
      final idByCode = {
        for (final f in await (select(
          foods,
        )..where((t) => t.source.equals('mext2023'))).get())
          f.sourceCode: f.id,
      };
      final rows = <(int foodId, int nutrientId, double amount)>[];
      for (final f in foodList) {
        final foodId = idByCode[f['code'] as String]!;
        final values = f['values'] as List;
        for (var i = 0; i < keysInOrder.length; i++) {
          final v = values[i];
          if (v == null) continue;
          rows.add((foodId, idByKey[keysInOrder[i]]!, (v as num).toDouble()));
        }
      }
      await _insertFoodNutrients(rows);
    });
  }

  // 食品ごとの栄養素量(約5万行)を、まとめて登録する。
  //
  // 1行ずつ INSERT すると、初回起動の待ち時間が数秒になっていた。
  // そこで「1回の INSERT に300行ぶんの値を並べる」形にして、実行回数を減らしている。
  // (1回に渡せる値の数には上限があるため、300行×3列 = 900個に収めている)
  Future<void> _insertFoodNutrients(
    List<(int foodId, int nutrientId, double amount)> rows,
  ) async {
    const chunkSize = 300;
    for (var start = 0; start < rows.length; start += chunkSize) {
      final end = start + chunkSize < rows.length
          ? start + chunkSize
          : rows.length;
      final part = rows.sublist(start, end);
      final placeholders = List.filled(part.length, '(?, ?, ?)').join(', ');
      await customStatement(
        'INSERT INTO food_nutrients (food_id, nutrient_id, amount_per100g) '
        'VALUES $placeholders',
        [
          for (final r in part) ...[r.$1, r.$2, r.$3],
        ],
      );
    }
  }

  // JSONの食品1件分から、foods テーブルに入れる行を作る。
  FoodsCompanion _foodCompanion(Map<String, dynamic> f) {
    final name = f['name'] as String;
    final aliases = ((f['aliases'] as List?) ?? const []).cast<String>();
    final serving = f['serving'] as Map<String, dynamic>?;
    return FoodsCompanion.insert(
      name: name,
      // 「1食分」の目安が無い食品は、100gを基準にする。
      servingLabel: serving == null ? '100g' : serving['label'] as String,
      servingG: serving == null ? 100 : (serving['g'] as num).toDouble(),
      source: const Value('mext2023'),
      sourceCode: Value(f['code'] as String),
      category: Value(f['group'] as String?),
      aliases: Value(aliases.isEmpty ? null : aliases.join('、')),
      searchKey: Value(
        buildSearchKey(name, aliases: aliases, category: f['group'] as String?),
      ),
    );
  }

  // プロフィールは「アプリ全体でただ1行」として扱う(認証機能が無いため)。
  // まだ1行も無ければ、全項目デフォルト値の行を作ってから返す。
  Future<Profile> loadOrCreateProfile() async {
    final existing = await (select(profiles)..limit(1)).getSingleOrNull();
    if (existing != null) return existing;

    final id = await into(profiles).insert(const ProfilesCompanion());
    return (select(profiles)..where((t) => t.id.equals(id))).getSingle();
  }
}

// --- DB接続の実体 ---
//
// LazyDatabase は「実際にDBへの操作が発生した瞬間」に接続を開く仕組み。
// アプリ起動時に毎回DBファイルを開きにいくと起動が遅くなるため、遅延させている。
//
// NativeDatabase は端末のローカルストレージにSQLiteのファイルとして保存する方式。
// これが要件定義で決めた「オフライン対応(ローカルファースト)」を実現している部分。
// クラウド同期(Supabase)は別のフェーズで追加する。
LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'fitness_app.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
