// 分割法の画面(SplitEditorScreen)のウィジェットテスト。
//
// 分割法の画面には、これまでテストが無かった。分割法の読み込み・保存を担当クラスに移す前に、
// いまの動き(テンプレートの選択・カスタムでの日と部位の編集・保存と読み込み)を、ここで確かめる。
//
// アプリのコードは変えず、いまの動きを、そのまま確かめる。データベースは、ファイルを作らない
// インメモリを使う。保存された中身は、テストの側から直接データベースを読んで確かめる。

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/database/app_database.dart';
import 'package:fitness_app/screens/split_editor_screen.dart';
import 'package:fitness_app/theme/app_theme.dart';

import 'helpers/pump_helpers.dart';

// 分割法の画面を開いて、「保存する」で戻ってきた回数を表示するだけの、テスト用の画面。
// (分割法の画面は、保存すると true を前の画面に返して閉じる作りなので、それを受け取って確かめる)
class _Host extends StatefulWidget {
  const _Host({required this.database, required this.profileId});

  final AppDatabase database;
  final int profileId;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int _savedCount = 0;

  Future<void> _open() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SplitEditorScreen(
          database: widget.database,
          profileId: widget.profileId,
        ),
      ),
    );
    if (saved == true) setState(() => _savedCount++);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('保存した回数: $_savedCount'),
            FilledButton(onPressed: _open, child: const Text('分割法を開く')),
          ],
        ),
      ),
    );
  }
}

void main() {
  late AppDatabase db;
  late int profileId;

  setUp(() async {
    db = AppDatabase.forTesting();
    // 基本情報を1件作る(最初は、分割法が結び付いていない)。
    profileId = (await db.loadOrCreateProfile()).id;
  });

  // テスト用の画面を表示する。
  Future<void> showHost(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: _Host(database: db, profileId: profileId),
      ),
    );
  }

  // 分割法の画面を開き、読み込みが終わって日の一覧が出るまで待つ。
  Future<void> openEditor(WidgetTester tester) async {
    await tester.tap(find.text('分割法を開く'));
    await pumpUntilFound(tester, find.textContaining('Day 1'));
    await tester.pumpAndSettle();
  }

  // 「保存する」を押し、保存が終わって前の画面に戻るまで待つ。
  // count は、このテストの中で何回目の保存か(前の保存の表示で、早合点しないため)。
  Future<void> saveAndClose(WidgetTester tester, int count) async {
    await tester.tap(find.text('保存する'));
    await pumpUntilFound(tester, find.text('保存した回数: $count'));
    await tester.pumpAndSettle();
    expect(find.text('分割法を編集'), findsNothing);
  }

  // i 番目の日の「部位を編集」を開き、parts の部位を押して(選ぶ/外す)、「決定」する。
  Future<void> toggleParts(
    WidgetTester tester,
    int i,
    List<String> parts,
  ) async {
    await tester.tap(find.widgetWithText(TextButton, '部位を編集').at(i));
    await tester.pumpAndSettle();
    for (final part in parts) {
      await tester.tap(find.widgetWithText(FilterChip, part));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('決定'));
    await tester.pumpAndSettle();
  }

  // 画面を破棄してから、DBを閉じる。
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  }

  // 画面に並んでいる日の表示(上から順に)。例: 「Day 1  プッシュ」
  List<String> dayTitles(WidgetTester tester) => [
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
      (tile.title! as Text).data!,
  ];

  // そのテンプレートのチップが、選ばれた状態か。
  bool isSelected(WidgetTester tester, String preset) => tester
      .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, preset))
      .selected;

  // 基本情報に結び付いている分割法の番号(結び付いていなければ null)。
  Future<int?> activeSplitId(WidgetTester tester) async {
    final profile = await tester.runAsync(
      () => (db.select(
        db.profiles,
      )..where((t) => t.id.equals(profileId))).getSingle(),
    );
    return profile!.activeSplitId;
  }

  // 保存された分割法の、テンプレート名。
  Future<String> savedPreset(WidgetTester tester, int splitId) async {
    final split = await tester.runAsync(
      () => (db.select(
        db.trainingSplits,
      )..where((t) => t.id.equals(splitId))).getSingle(),
    );
    return split!.preset;
  }

  // 保存された分割法の日と部位(順番どおり)。例: 「上半身: 胸・背中」。名前が無い日は「名前なし」。
  Future<List<String>> savedDays(WidgetTester tester, int splitId) async {
    final result = await tester.runAsync(() async {
      final days =
          await (db.select(db.splitDays)
                ..where((t) => t.splitId.equals(splitId))
                ..orderBy([(t) => OrderingTerm.asc(t.orderIndex)]))
              .get();
      final lines = <String>[];
      for (final d in days) {
        final parts = await (db.select(
          db.splitDayParts,
        )..where((t) => t.splitDayId.equals(d.id))).get();
        lines.add(
          '${d.label ?? '名前なし'}: ${parts.map((p) => p.bodyPart).join('・')}',
        );
      }
      return lines;
    });
    return result!;
  }

  testWidgets('分割法をまだ設定していない時は、PPLの3日(プッシュ・プル・レッグ)が出る', (tester) async {
    await showHost(tester);
    await openEditor(tester);

    expect(find.text('分割法を編集'), findsOneWidget);
    expect(isSelected(tester, 'PPL'), isTrue);
    expect(find.text(presetDescriptions['PPL']!), findsOneWidget);
    expect(dayTitles(tester), ['Day 1  プッシュ', 'Day 2  プル', 'Day 3  レッグ']);
    // 日を増やす・減らすボタンは、カスタムの時だけ出る。
    expect(find.text('＋ 日を追加'), findsNothing);
    expect(find.text('− 最後の日を削除'), findsNothing);

    await finish(tester);
  });

  testWidgets('テンプレートを選んで保存すると、データベースに入り、基本情報に結び付く', (tester) async {
    await showHost(tester);
    await openEditor(tester);

    await tester.tap(find.widgetWithText(ChoiceChip, '上下2分割'));
    await tester.pumpAndSettle();
    expect(isSelected(tester, '上下2分割'), isTrue);
    expect(isSelected(tester, 'PPL'), isFalse);
    expect(dayTitles(tester), ['Day 1  上半身', 'Day 2  下半身']);

    await saveAndClose(tester, 1);

    final splitId = await activeSplitId(tester);
    expect(splitId, isNotNull);
    expect(await savedPreset(tester, splitId!), '上下2分割');
    expect(await savedDays(tester, splitId), [
      '上半身: 胸・背中・肩・二頭・三頭',
      '下半身: 脚・臀部・腹筋',
    ]);

    await finish(tester);
  });

  testWidgets('保存したあとに開き直すと、保存した内容が出る', (tester) async {
    await showHost(tester);
    await openEditor(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, '4分割'));
    await tester.pumpAndSettle();
    await saveAndClose(tester, 1);

    await openEditor(tester);

    expect(isSelected(tester, '4分割'), isTrue);
    expect(isSelected(tester, 'PPL'), isFalse);
    // 4分割の日には名前が無いので、部位をつなげた表示になる。
    expect(dayTitles(tester), [
      'Day 1  胸・三頭',
      'Day 2  背中・二頭',
      'Day 3  脚・臀部',
      'Day 4  肩・腹筋',
    ]);

    await finish(tester);
  });

  testWidgets('保存し直すと、前の日と部位は消えて、新しい内容に入れ替わる', (tester) async {
    await showHost(tester);
    await openEditor(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, '5分割'));
    await tester.pumpAndSettle();
    await saveAndClose(tester, 1);
    final firstSplitId = await activeSplitId(tester);

    await openEditor(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, '全身法'));
    await tester.pumpAndSettle();
    await saveAndClose(tester, 2);

    // 分割法そのものは作り直さず、同じものの中身を入れ替える。
    expect(await activeSplitId(tester), firstSplitId);
    expect(await savedPreset(tester, firstSplitId!), '全身法');
    expect(await savedDays(tester, firstSplitId), ['全身: 全身']);
    // 5分割の時の日(5日)と部位(6つ)は、残っていない。
    final counts = await tester.runAsync(
      () async => [
        (await db.select(db.trainingSplits).get()).length,
        (await db.select(db.splitDays).get()).length,
        (await db.select(db.splitDayParts).get()).length,
      ],
    );
    expect(counts, [1, 1, 1]);

    await finish(tester);
  });

  testWidgets('カスタムで日を足したり部位を編集したりして、保存できる', (tester) async {
    await showHost(tester);
    await openEditor(tester);

    // テンプレートの日の部位を編集すると、日の名前(プッシュ)は外れて、部位をつなげた表示になる。
    await toggleParts(tester, 0, ['腹筋']);
    expect(dayTitles(tester).first, 'Day 1  胸・肩・三頭・腹筋');

    // カスタムにすると、部位が未設定の1日から始まる。
    await tester.tap(find.widgetWithText(ChoiceChip, 'カスタム'));
    await tester.pumpAndSettle();
    expect(find.text(presetDescriptions['カスタム']!), findsOneWidget);
    expect(dayTitles(tester), ['Day 1  未設定']);
    // 1日しか無い時は、日を削除できない。
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, '− 最後の日を削除'),
          )
          .onPressed,
      isNull,
    );

    // 日を2つ足して、最後の1つを削除する(2日になる)。
    await tester.tap(find.text('＋ 日を追加'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('＋ 日を追加'));
    await tester.pumpAndSettle();
    expect(dayTitles(tester), hasLength(3));
    await tester.tap(find.text('− 最後の日を削除'));
    await tester.pumpAndSettle();
    expect(dayTitles(tester), hasLength(2));

    // それぞれの日の部位を選ぶ。
    await toggleParts(tester, 0, ['胸', '三頭']);
    await toggleParts(tester, 1, ['背中']);
    expect(dayTitles(tester), ['Day 1  胸・三頭', 'Day 2  背中']);

    await saveAndClose(tester, 1);

    final splitId = await activeSplitId(tester);
    expect(await savedPreset(tester, splitId!), 'カスタム');
    expect(await savedDays(tester, splitId), ['名前なし: 胸・三頭', '名前なし: 背中']);

    await finish(tester);
  });
}
