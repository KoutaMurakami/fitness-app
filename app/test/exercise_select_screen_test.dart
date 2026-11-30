// 種目選択画面(ExerciseSelectScreen)のウィジェットテスト。
//
// 種目を選ぶ流れは、マイトレの種目の追加や、筋トレのホームの「種目を選んで記録する」のテストで
// 通っているが、一覧の並び・絞り込みと、「リストにない種目を手入力する」の流れは、
// これまでテストが無かった。種目のデータの読み書きを担当クラスに移す前に、ここで確かめる。
//
// アプリのコードは変えず、いまの動きを、そのまま確かめる。データベースは、ファイルを作らない
// インメモリを使う。種目選択画面は、データベースの変化を監視している(StreamBuilder)ので、
// テストの側からの書き込みは、画面を開く前だけにする。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/database/app_database.dart';
import 'package:fitness_app/screens/exercise_select_screen.dart';
import 'package:fitness_app/theme/app_theme.dart';

import 'helpers/pump_helpers.dart';

// 種目選択画面を開いて、選ばれた種目を表示するだけの、テスト用の画面。
// (種目選択画面は、選んだ種目を、前の画面に返す作りなので、それを受け取って確かめる)
class _Host extends StatefulWidget {
  const _Host({required this.database});

  final AppDatabase database;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String _picked = 'まだ選んでいない';

  Future<void> _open() async {
    final exercise = await Navigator.push<Exercise>(
      context,
      MaterialPageRoute(
        builder: (_) => ExerciseSelectScreen(database: widget.database),
      ),
    );
    if (exercise != null) setState(() => _picked = '選んだ種目: ${exercise.name}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_picked),
            FilledButton(onPressed: _open, child: const Text('種目選択を開く')),
          ],
        ),
      ),
    );
  }
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting();
    Future<void> add(String name, String bodyPart) => db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(name: name, bodyPart: bodyPart));
    // 名前の順と、作った順を、わざと変えておく。
    await add('ベンチプレス', '胸');
    await add('スクワット', '脚');
    await add('デッドリフト', '背中');
  });

  // テスト用の画面から、種目選択画面を開き、一覧が出るまで待つ。
  Future<void> openSelect(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: _Host(database: db),
      ),
    );
    await tester.tap(find.text('種目選択を開く'));
    await tester.pumpAndSettle();
    await pumpUntilFound(tester, find.widgetWithText(ListTile, 'ベンチプレス'));
    await tester.pumpAndSettle();
  }

  // 画面を破棄してから、DBを閉じる(データベースの監視の後片付けのため、少し待つ)。
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  }

  // 一覧に並んでいる種目名(上から順に)。
  List<String> listedNames(WidgetTester tester) => [
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
      (tile.title! as Text).data!,
  ];

  testWidgets('種目は名前の順に並ぶ。部位のチップと検索で絞り込める', (tester) async {
    await openSelect(tester);

    expect(listedNames(tester), ['スクワット', 'デッドリフト', 'ベンチプレス']);

    // 部位「胸」で絞り込む。
    await tester.tap(find.widgetWithText(ChoiceChip, '胸'));
    await tester.pumpAndSettle();
    expect(listedNames(tester), ['ベンチプレス']);

    // 「すべて」に戻して、名前の一部で検索する。
    await tester.tap(find.widgetWithText(ChoiceChip, 'すべて'));
    await tester.enterText(find.byType(TextField), 'リフト');
    await tester.pumpAndSettle();
    expect(listedNames(tester), ['デッドリフト']);

    // 当てはまる種目が無い時の案内。
    await tester.enterText(find.byType(TextField), 'ありえない種目');
    await tester.pumpAndSettle();
    expect(find.text('該当する種目がありません'), findsOneWidget);

    await finish(tester);
  });

  testWidgets('種目をタップすると、その種目が選ばれて、前の画面に戻る', (tester) async {
    await openSelect(tester);

    await tester.tap(find.widgetWithText(ListTile, 'スクワット'));
    await tester.pumpAndSettle();

    expect(find.text('種目を選ぶ'), findsNothing);
    expect(find.text('選んだ種目: スクワット'), findsOneWidget);

    await finish(tester);
  });

  testWidgets('「リストにない種目を手入力する」で追加すると、自分の種目として保存され、選ばれて戻る', (tester) async {
    await openSelect(tester);

    await tester.tap(find.text('リストにない種目を手入力する'));
    await tester.pumpAndSettle();
    expect(find.text('種目を手入力する'), findsOneWidget);

    // 種目名を入れて、部位を「脚」にする(最初は「胸」)。
    await tester.enterText(
      find.widgetWithText(TextField, '種目名'),
      'ブルガリアンスクワット',
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('脚').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('追加する'));
    await pumpUntilFound(tester, find.text('選んだ種目: ブルガリアンスクワット'));
    await tester.pumpAndSettle();

    // 手入力の画面も、種目選択画面も閉じて、追加した種目が選ばれた状態で戻る。
    expect(find.text('種目を手入力する'), findsNothing);
    expect(find.text('種目を選ぶ'), findsNothing);
    expect(find.text('選んだ種目: ブルガリアンスクワット'), findsOneWidget);
    // データベースには、自分の種目(isCustom)として入る。
    final rows = await tester.runAsync(
      () => (db.select(
        db.exercises,
      )..where((t) => t.name.equals('ブルガリアンスクワット'))).get(),
    );
    expect(rows, hasLength(1));
    expect(rows!.single.bodyPart, '脚');
    expect(rows.single.isCustom, isTrue);

    await finish(tester);
  });

  testWidgets('手入力で、種目名が空のままだと、追加されない。「キャンセル」で、種目選択に戻る', (tester) async {
    await openSelect(tester);

    await tester.tap(find.text('リストにない種目を手入力する'));
    await tester.pumpAndSettle();

    // 種目名が空のまま「追加する」を押しても、何も起きない(手入力の画面のまま)。
    await tester.tap(find.text('追加する'));
    await tester.pumpAndSettle();
    expect(find.text('種目を手入力する'), findsOneWidget);

    // 「キャンセル」で、種目選択画面に戻る(何も選ばれていない)。
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('種目を手入力する'), findsNothing);
    expect(find.text('種目を選ぶ'), findsOneWidget);

    final rows = await tester.runAsync(() => db.select(db.exercises).get());
    expect(rows, hasLength(3)); // 増えていない

    await finish(tester);
  });
}
