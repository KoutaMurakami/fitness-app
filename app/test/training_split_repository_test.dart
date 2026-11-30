// 分割法の読み書き(TrainingSplitRepository)のテスト。
//
// 画面は使わず、ファイルを作らないインメモリDBだけで、読み込み・新規作成・入れ替えを確かめる。

import 'package:flutter_test/flutter_test.dart';

import 'package:fitness_app/data/training_split_repository.dart';
import 'package:fitness_app/database/app_database.dart';

void main() {
  late AppDatabase db;
  late TrainingSplitRepository repo;
  late int profileId;

  setUp(() async {
    db = AppDatabase.forTesting();
    repo = TrainingSplitRepository(db);
    profileId = (await db.loadOrCreateProfile()).id;
  });

  tearDown(() => db.close());

  Future<int?> activeSplitId() async => (await (db.select(
    db.profiles,
  )..where((t) => t.id.equals(profileId))).getSingle()).activeSplitId;

  // 読んだ分割法の日を、確かめやすい文字にする。例: 「プッシュ: 胸・肩」。名前が無い日は「名前なし」。
  List<String> describe(SavedSplit split) => [
    for (final d in split.days) '${d.label ?? '名前なし'}: ${d.parts.join('・')}',
  ];

  test('まだ設定していない時は、null になる', () async {
    expect(await repo.loadActiveSplit(profileId), isNull);
  });

  test('初めて保存すると、分割法が作られ、基本情報に結び付く', () async {
    await repo.saveSplit(
      profileId,
      preset: '上下2分割',
      days: const [
        SplitDayData(label: '上半身', parts: ['胸', '背中']),
        SplitDayData(label: '下半身', parts: ['脚']),
      ],
    );

    final splitId = await activeSplitId();
    expect(splitId, isNotNull);
    final splits = await db.select(db.trainingSplits).get();
    expect(splits.map((s) => s.id), [splitId]);
    expect(splits.single.preset, '上下2分割');
  });

  test('読み込むと、日の順番・名前(名前なしを含む)・部位が、保存した通りに戻る', () async {
    await repo.saveSplit(
      profileId,
      preset: 'カスタム',
      days: const [
        SplitDayData(label: 'プッシュ', parts: ['胸', '肩', '三頭']),
        SplitDayData(label: null, parts: ['背中', '二頭']),
        SplitDayData(label: '', parts: ['脚']),
        SplitDayData(label: null, parts: []),
      ],
    );

    final split = await repo.loadActiveSplit(profileId);
    expect(split!.preset, 'カスタム');
    expect(describe(split), ['プッシュ: 胸・肩・三頭', '名前なし: 背中・二頭', ': 脚', '名前なし: ']);
  });

  test('保存し直すと、同じ分割法の中身が入れ替わり、前の日と部位は残らない', () async {
    await repo.saveSplit(
      profileId,
      preset: 'PPL',
      days: const [
        SplitDayData(label: 'プッシュ', parts: ['胸', '肩', '三頭']),
        SplitDayData(label: 'プル', parts: ['背中', '二頭']),
        SplitDayData(label: 'レッグ', parts: ['脚', '臀部']),
      ],
    );
    final firstId = await activeSplitId();

    await repo.saveSplit(
      profileId,
      preset: '全身法',
      days: const [
        SplitDayData(label: '全身', parts: ['全身']),
      ],
    );

    expect(await activeSplitId(), firstId);
    final split = await repo.loadActiveSplit(profileId);
    expect(split!.preset, '全身法');
    expect(describe(split), ['全身: 全身']);
    expect(await db.select(db.trainingSplits).get(), hasLength(1));
    expect(await db.select(db.splitDays).get(), hasLength(1));
    expect(await db.select(db.splitDayParts).get(), hasLength(1));
  });
}
