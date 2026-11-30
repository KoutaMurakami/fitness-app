// 進捗写真の画面(ProgressPhotosScreen)のウィジェットテスト。
//
// 実際のカメラ・写真アプリは使えないので、写真を取ってくる部分(PhotoSource)を
// ダミーに差し替える。写真も、中身が適当なダミーのファイルで、本物は使わない。
// 画像の中身(見た目)ではなく、「一覧に出る・消える」「DBとファイルがそろう」を確かめる。

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:fitness_app/data/photo_source.dart';
import 'package:fitness_app/data/progress_photo_repository.dart';
import 'package:fitness_app/database/app_database.dart';
import 'package:fitness_app/main.dart';
import 'package:fitness_app/screens/progress_photos_screen.dart';
import 'package:fitness_app/theme/app_theme.dart';

import 'helpers/pump_helpers.dart';

// 写真の取得を、決まった結果で返すダミー。
class FakePhotoSource implements PhotoSource {
  File? next; // 次に返す写真(null なら、選ぶのをやめた扱い)
  Object? error; // 設定すると、取得に失敗する
  final origins = <PhotoOrigin>[]; // どの取り方で呼ばれたか

  @override
  Future<File?> pick(PhotoOrigin origin) async {
    origins.add(origin);
    final e = error;
    if (e != null) throw e;
    return next;
  }
}

// 「コピー(保存)」だけが、決まったエラーで失敗するダミーの写真ファイル。
// 容量不足など、本物では起こしにくい失敗を再現する。それ以外は、本物のファイルと同じに動く。
class CopyFailsFile extends Fake implements File {
  CopyFailsFile(this._real, this._error);

  final File _real;
  final Object _error;

  @override
  String get path => _real.path;

  @override
  Future<bool> exists() => _real.exists();

  @override
  Future<int> length() => _real.length();

  @override
  Future<Uint8List> readAsBytes() => _real.readAsBytes();

  @override
  Future<File> copy(String newPath) async => throw _error;
}

void main() {
  late AppDatabase db;
  late Directory root; // 使い捨ての一時フォルダ
  late Directory photoDir; // アプリ専用の保存先(テスト用)
  late Directory pickedDir; // カメラや写真アプリから受け取った一時ファイルの置き場(テスト用)
  late FakePhotoSource source;
  var counter = 0;

  File dummyImage() {
    counter++;
    final file = File(p.join(pickedDir.path, '$counter.jpg'));
    file.writeAsBytesSync([0xFF, 0xD8, 0xFF, counter]);
    return file;
  }

  // 今日の日付と向きから、一覧に出るラベル(例: 「11/20 横」)を作る。
  String todayLabel(String poseLabel) {
    final n = DateTime.now();
    return '${n.month}/${n.day} $poseLabel';
  }

  setUp(() {
    db = AppDatabase.forTesting();
    root = Directory.systemTemp.createTempSync('fitness_photos_screen_');
    photoDir = Directory(p.join(root.path, 'progress_photos'));
    pickedDir = Directory(p.join(root.path, 'picked'))..createSync();
    source = FakePhotoSource();
  });

  tearDown(() => deleteTempDir(root));

  // 指定した大きさ(バイト)の、中身が適当なダミー写真。
  File sizedImage(int bytes) {
    counter++;
    final file = File(p.join(pickedDir.path, '$counter.jpg'));
    file.writeAsBytesSync(List.filled(bytes, 0xAB));
    return file;
  }

  // tempDirectories は、保存後に一時コピーを消す対象のフォルダ。決まった場所以外は消さないよう、
  // 普段は空(何も消さない)にして、必要なテストだけ指定する。
  // usageNoticeBytes は、容量のお知らせを出す大きさ。指定しなければ、本物の基準(200MB)。
  Future<void> pumpScreen(
    WidgetTester tester, {
    List<Directory> tempDirectories = const [],
    int? usageNoticeBytes,
    Directory? photoDirectory,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: ProgressPhotosScreen(
          database: db,
          photoSource: source,
          photoDirectory: photoDirectory ?? photoDir,
          tempDirectories: tempDirectories,
          usageNoticeBytes: usageNoticeBytes ?? photoUsageNoticeBytes,
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.byKey(const Key('add-photo-tile')));
  }

  // Driftの監視(Stream)の後片付けタイマーが残らないように、先に画面を破棄してからDBを閉じる。
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  }

  // 「＋」を押して、取り方(カメラ/端末から選ぶ)を選ぶところまで進める。
  Future<void> tapAddAndChoose(WidgetTester tester, String choice) async {
    await tester.tap(find.byKey(const Key('add-photo-tile')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(choice));
  }

  testWidgets('写真が無い時は、案内と「＋」が出る', (tester) async {
    await pumpScreen(tester);

    expect(find.textContaining('まだ写真がありません'), findsOneWidget);
    expect(find.byKey(const Key('add-photo-tile')), findsOneWidget);
    // 写真が無い時は、枚数・大きさも、容量のお知らせも出ない。
    expect(find.byKey(const Key('usage-label')), findsNothing);
    expect(find.byKey(const Key('usage-notice')), findsNothing);

    await finish(tester);
  });

  testWidgets('「＋」から端末の写真を選び、向きとメモを入れて保存すると、一覧に出る', (tester) async {
    source.next = dummyImage();
    await pumpScreen(tester);

    await tapAddAndChoose(tester, '端末の写真から選ぶ');
    await pumpUntilFound(tester, find.text('保存する'));
    await tester.pumpAndSettle();
    expect(source.origins, [PhotoOrigin.gallery]);

    await tester.tap(find.text('横'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'メモ(任意)'), '朝・空腹時');
    await tester.tap(find.text('保存する'));

    final label = todayLabel('横');
    await pumpUntilFound(tester, find.text(label));
    await tester.pumpAndSettle();

    // 一覧に出て、「案内」は消える。
    expect(find.text(label), findsOneWidget);
    expect(find.textContaining('まだ写真がありません'), findsNothing);

    // DBと画像ファイルが、そろって1件増えている。
    final rows = await tester.runAsync(
      () => db.select(db.progressPhotos).get(),
    );
    expect(rows, hasLength(1));
    expect(rows!.single.pose, photoPoseSide);
    expect(rows.single.note, '朝・空腹時');
    expect(photoDir.listSync(), hasLength(1));

    await finish(tester);
  });

  testWidgets('「カメラで撮る」を選ぶとカメラで取得する。撮らずに戻った時は、何も追加されない', (tester) async {
    source.next = null; // 撮らずに戻った
    await pumpScreen(tester);

    await tapAddAndChoose(tester, 'カメラで撮る');
    await tester.pumpAndSettle();

    expect(source.origins, [PhotoOrigin.camera]);
    expect(find.text('保存する'), findsNothing);
    final rows = await tester.runAsync(
      () => db.select(db.progressPhotos).get(),
    );
    expect(rows, isEmpty);

    await finish(tester);
  });

  testWidgets('日付・向き・メモの入力でキャンセルすると、何も追加されない', (tester) async {
    source.next = dummyImage();
    await pumpScreen(tester);

    await tapAddAndChoose(tester, '端末の写真から選ぶ');
    await pumpUntilFound(tester, find.text('保存する'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();

    final rows = await tester.runAsync(
      () => db.select(db.progressPhotos).get(),
    );
    expect(rows, isEmpty);
    expect(photoDir.existsSync(), isFalse);

    await finish(tester);
  });

  testWidgets('カメラや写真を使えなかった時は、案内を出して、何も追加しない', (tester) async {
    source.error = PlatformException(code: 'camera_access_denied');
    await pumpScreen(tester);

    await tapAddAndChoose(tester, 'カメラで撮る');
    await pumpUntilFound(tester, find.textContaining('許可されているか確認'));
    await tester.pumpAndSettle();

    expect(find.textContaining('許可されているか確認'), findsOneWidget);
    final rows = await tester.runAsync(
      () => db.select(db.progressPhotos).get(),
    );
    expect(rows, isEmpty);

    await finish(tester);
  });

  testWidgets('写真をタップして拡大し、削除すると、一覧とファイルから消える', (tester) async {
    final repo = ProgressPhotoRepository(db, photoDir);
    final photo = await tester.runAsync(
      () => repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 8, 1),
        pose: photoPoseBack,
        note: '夜',
      ),
    );
    await pumpScreen(tester);
    await pumpUntilFound(tester, find.text('8/1 背中'));

    // 拡大表示: 日付・向き・メモが出る。
    await tester.tap(find.text('8/1 背中'));
    await tester.pumpAndSettle();
    expect(find.text('2026年8月1日'), findsOneWidget);
    expect(find.text('向き: 背中'), findsOneWidget);
    expect(find.text('メモ: 夜'), findsOneWidget);

    // 画像の読み込みが終わるのを待つ(ダミー画像なので、読めない印が出る。一覧と拡大の2か所)。
    // Windowsでは、読み込み中のファイルは削除できないため、実際の操作と同じく、読み込み後に削除する。
    await pumpUntil(
      tester,
      () => find.byIcon(Icons.broken_image_outlined).evaluate().length >= 2,
    );

    // 削除(確認つき)。
    await tester.tap(find.byKey(const Key('delete-photo')));
    await tester.pumpAndSettle();
    expect(find.text('この写真を削除しますか?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '削除'));
    await pumpUntilGone(tester, find.text('2026年8月1日'));
    await tester.pumpAndSettle();

    expect(find.text('8/1 背中'), findsNothing);
    expect(repo.fileOf(photo!).existsSync(), isFalse);
    final rows = await tester.runAsync(
      () => db.select(db.progressPhotos).get(),
    );
    expect(rows, isEmpty);

    await finish(tester);
  });

  testWidgets('削除の確認でキャンセルすると、写真は残る', (tester) async {
    final repo = ProgressPhotoRepository(db, photoDir);
    final photo = await tester.runAsync(
      () => repo.addPhoto(source: dummyImage(), takenAt: DateTime(2026, 8, 1)),
    );
    await pumpScreen(tester);
    await pumpUntilFound(tester, find.text('8/1 正面'));

    await tester.tap(find.text('8/1 正面'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-photo')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
    await tester.pumpAndSettle();

    // 拡大表示のまま、写真もファイルも残っている。
    expect(find.text('2026年8月1日'), findsOneWidget);
    expect(repo.fileOf(photo!).existsSync(), isTrue);
    final rows = await tester.runAsync(
      () => db.select(db.progressPhotos).get(),
    );
    expect(rows, hasLength(1));

    await finish(tester);
  });

  group('写真が使っている容量', () {
    // 写真が2枚以上だと、上の比較カードが大きくなり、標準のテスト画面(小さい)では、
    // 「すべての写真」の見出しが描かれる範囲の外になる。縦に長い画面にして、見出しまで描かれるようにする。
    void useTallScreen(WidgetTester tester) {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }

    // 画面から写真を1枚追加する(「＋」→端末の写真→保存)。
    // 画面が写真の一覧を監視している間は、テストからDBへ直接書き込むと、待ち合わせが固まるため、
    // 追加は、実際の操作と同じく画面から行う。
    Future<void> addFromScreen(WidgetTester tester, File image) async {
      source.next = image;
      await tapAddAndChoose(tester, '端末の写真から選ぶ');
      await pumpUntilFound(tester, find.text('保存する'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存する'));
    }

    // 写真を、画面を開く前にあらかじめ追加しておく。
    Future<void> seed(WidgetTester tester, List<int> sizes) async {
      final repo = ProgressPhotoRepository(db, photoDir);
      await tester.runAsync(() async {
        for (var i = 0; i < sizes.length; i++) {
          await repo.addPhoto(
            source: sizedImage(sizes[i]),
            takenAt: DateTime(2026, 8, 1 + i),
          );
        }
      });
    }

    testWidgets('枚数と合計の大きさが「すべての写真」の右に出る。基準に届かなければ、お知らせは出ない', (tester) async {
      useTallScreen(tester);
      await seed(tester, [1024 * 1024, 512 * 1024]);
      await pumpScreen(tester);

      expect(find.text('すべての写真'), findsOneWidget);
      expect(find.text('2枚・約1.5MB'), findsOneWidget);
      expect(find.byKey(const Key('usage-notice')), findsNothing);

      await finish(tester);
    });

    testWidgets('写真を追加すると、枚数と大きさが更新される', (tester) async {
      useTallScreen(tester);
      await seed(tester, [1024 * 1024]);
      await pumpScreen(tester);
      expect(find.text('1枚・約1.0MB'), findsOneWidget);

      await addFromScreen(tester, sizedImage(512 * 1024));
      await pumpUntilFound(tester, find.text('2枚・約1.5MB'));

      expect(find.text('2枚・約1.5MB'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('写真を削除すると、枚数と大きさが更新される', (tester) async {
      useTallScreen(tester);
      await seed(tester, [1024 * 1024, 512 * 1024]);
      await pumpScreen(tester);
      expect(find.text('2枚・約1.5MB'), findsOneWidget);

      // 古い方(8/1、1MB)を開いて削除する。画像の読み込みが終わるのを待ってから消す。
      await tester.tap(find.text('8/1 正面'));
      await tester.pumpAndSettle();
      await pumpUntil(
        tester,
        () => find.byIcon(Icons.broken_image_outlined).evaluate().length >= 3,
      );
      await tester.tap(find.byKey(const Key('delete-photo')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '削除'));
      await pumpUntilFound(tester, find.text('1枚・1MB未満'));
      await tester.pumpAndSettle();

      expect(find.text('1枚・1MB未満'), findsOneWidget);

      await finish(tester);
    });

    testWidgets('合計が基準以上だと、お知らせが出る。閉じると、追加しても出ない', (tester) async {
      // 基準を1MBにして、2MBの写真を1枚入れる(本物の基準は200MB)。
      useTallScreen(tester);
      await seed(tester, [2 * 1024 * 1024]);
      await pumpScreen(tester, usageNoticeBytes: 1024 * 1024);

      expect(find.byKey(const Key('usage-notice')), findsOneWidget);
      expect(find.textContaining('写真が約2.0MBになりました(1枚)'), findsOneWidget);
      expect(find.textContaining('整理をおすすめします'), findsOneWidget);

      await tester.tap(find.byKey(const Key('dismiss-usage-notice')));
      await tester.pump();
      expect(find.byKey(const Key('usage-notice')), findsNothing);

      // 閉じたあとに写真が増えても、この画面を開いている間は出ない。
      await addFromScreen(tester, sizedImage(2 * 1024 * 1024));
      await pumpUntilFound(tester, find.text('2枚・約4.0MB'));
      expect(find.byKey(const Key('usage-notice')), findsNothing);

      await finish(tester);
    });

    testWidgets('画面を開き直すと、お知らせはまた出る', (tester) async {
      await seed(tester, [2 * 1024 * 1024]);
      await pumpScreen(tester, usageNoticeBytes: 1024 * 1024);
      await tester.tap(find.byKey(const Key('dismiss-usage-notice')));
      await tester.pump();
      expect(find.byKey(const Key('usage-notice')), findsNothing);

      // 画面を閉じて、もう一度開く。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await pumpScreen(tester, usageNoticeBytes: 1024 * 1024);

      expect(find.byKey(const Key('usage-notice')), findsOneWidget);

      await finish(tester);
    });

    testWidgets('ちょうど基準の大きさなら出る。1バイトでも足りなければ出ない', (tester) async {
      await seed(tester, [1024 * 1024]);
      await pumpScreen(tester, usageNoticeBytes: 1024 * 1024);
      expect(find.byKey(const Key('usage-notice')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await pumpScreen(tester, usageNoticeBytes: 1024 * 1024 + 1);
      expect(find.byKey(const Key('usage-notice')), findsNothing);

      await finish(tester);
    });
  });

  group('保存したあとの一時コピー', () {
    testWidgets('一時フォルダの中のファイルなら、保存後に消える(保存した写真は残る)', (tester) async {
      final picked = dummyImage();
      source.next = picked;
      await pumpScreen(tester, tempDirectories: [pickedDir]);

      await tapAddAndChoose(tester, '端末の写真から選ぶ');
      await pumpUntilFound(tester, find.text('保存する'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存する'));
      await pumpUntilFound(tester, find.text(todayLabel('正面')));
      // 一時コピーの削除は、保存の直後に行われる。
      await pumpUntil(tester, () => !picked.existsSync());

      expect(picked.existsSync(), isFalse);
      expect(photoDir.listSync(), hasLength(1));

      await finish(tester);
    });

    testWidgets('一時フォルダの外のファイル(元の写真)は、消さない', (tester) async {
      final picked = dummyImage();
      source.next = picked;
      // 一時フォルダとして、別の空のフォルダだけを指定する。
      final otherTemp = Directory(p.join(root.path, 'other_temp'))
        ..createSync();
      await pumpScreen(tester, tempDirectories: [otherTemp]);

      await tapAddAndChoose(tester, '端末の写真から選ぶ');
      await pumpUntilFound(tester, find.text('保存する'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存する'));
      await pumpUntilFound(tester, find.text(todayLabel('正面')));
      await tester.pumpAndSettle();

      expect(picked.existsSync(), isTrue);
      expect(photoDir.listSync(), hasLength(1));

      await finish(tester);
    });

    testWidgets('保存できなかった時は、一時コピーを消さず、案内を出す', (tester) async {
      final picked = dummyImage();
      source.next = picked;
      // 保存先を、フォルダを作れない場所(ファイルの中)にして、保存を失敗させる。
      final blocker = File(p.join(root.path, 'blocker'))..writeAsBytesSync([1]);
      await pumpScreen(
        tester,
        tempDirectories: [pickedDir],
        photoDirectory: Directory(p.join(blocker.path, 'progress_photos')),
      );

      await tapAddAndChoose(tester, '端末の写真から選ぶ');
      await pumpUntilFound(tester, find.text('保存する'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存する'));
      await pumpUntilFound(tester, find.text('写真を保存できませんでした'));
      await tester.pumpAndSettle();

      // もう一度試せるように、元のファイルは残っている。
      expect(picked.existsSync(), isTrue);
      final rows = await tester.runAsync(
        () => db.select(db.progressPhotos).get(),
      );
      expect(rows, isEmpty);

      await finish(tester);
    });

    testWidgets('端末の空き容量が足りなくて保存できない時は、整理をうながす案内を出す', (tester) async {
      source.next = CopyFailsFile(
        dummyImage(),
        const FileSystemException(
          'No space left on device',
          'dummy',
          OSError('No space left on device', 28),
        ),
      );
      await pumpScreen(tester);

      await tapAddAndChoose(tester, '端末の写真から選ぶ');
      await pumpUntilFound(tester, find.text('保存する'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存する'));
      await pumpUntilFound(tester, find.textContaining('空き容量が足りない'));
      await tester.pumpAndSettle();

      expect(find.textContaining('不要な写真やアプリを整理'), findsOneWidget);
      expect(find.text('写真を保存できませんでした'), findsNothing);
      final rows = await tester.runAsync(
        () => db.select(db.progressPhotos).get(),
      );
      expect(rows, isEmpty);

      await finish(tester);
    });
  });

  testWidgets('「からだ」画面の「進捗写真 →」から、進捗写真の画面が開く', (tester) async {
    await tester.pumpWidget(FitnessApp(database: db));
    await tester.pump();
    await tester.tap(find.widgetWithText(NavigationDestination, 'からだ'));
    await tester.pump();

    await tester.tap(find.text('進捗写真 →'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // 画面の題名が出る。(テスト環境には、アプリ専用の保存場所が無いので、中身は案内になる)
    expect(find.text('進捗写真'), findsOneWidget);

    await finish(tester);
  });
}
