// 進捗写真の保存・一覧・削除(ProgressPhotoRepository)のテスト。
//
// 写真は、体の写真という性質上、テストにも本物は使わない。中身が適当なバイト列の
// ダミーファイルを作り、「ファイルとDBの両方が、そろって増える・減る」ことを確かめる。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:fitness_app/data/progress_photo_repository.dart';
import 'package:fitness_app/database/app_database.dart';

void main() {
  late AppDatabase db;
  late Directory root; // 使い捨ての一時フォルダ
  late Directory photoDir; // アプリ専用の保存先(テスト用。最初は作らない)
  late Directory pickedDir; // カメラや写真アプリから受け取った一時ファイルの置き場(テスト用)
  late ProgressPhotoRepository repo;
  var counter = 0;

  // テスト用のダミー画像。連番を中身に入れて、1枚ごとに中身が違うようにする。
  File dummyImage({String name = 'a.jpg'}) {
    counter++;
    final file = File(p.join(pickedDir.path, '${counter}_$name'));
    file.writeAsBytesSync([0xFF, 0xD8, 0xFF, counter]);
    return file;
  }

  setUp(() {
    db = AppDatabase.forTesting();
    root = Directory.systemTemp.createTempSync('fitness_photos_');
    photoDir = Directory(p.join(root.path, 'progress_photos'));
    pickedDir = Directory(p.join(root.path, 'picked'))..createSync();
    repo = ProgressPhotoRepository(db, photoDir);
  });

  tearDown(() async {
    await db.close();
    root.deleteSync(recursive: true);
  });

  group('追加', () {
    test('写真を追加すると、保存先にコピーされ、DBに1行入る(元のファイルは残る)', () async {
      final source = dummyImage();

      final photo = await repo.addPhoto(
        source: source,
        takenAt: DateTime(2026, 8, 1),
      );

      // 初期値: 向きは正面、メモなし。
      expect(photo.pose, photoPoseFront);
      expect(photo.note, isNull);
      expect(photo.takenAt, DateTime(2026, 8, 1));

      // 保存先のフォルダは、最初の写真を追加した時に作られる。
      final saved = repo.fileOf(photo);
      expect(saved.existsSync(), isTrue);
      expect(p.dirname(saved.path), photoDir.path);
      expect(saved.readAsBytesSync(), source.readAsBytesSync());

      // 受け取った一時ファイルは、そのまま残っている。
      expect(source.existsSync(), isTrue);
      expect(await repo.loadPhotos(), hasLength(1));
    });

    test('向き・メモ・日付が保存される。メモの前後の空白は取り除き、空白だけならメモなし', () async {
      final a = await repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 9, 11),
        pose: photoPoseSide,
        note: '  朝・空腹時  ',
      );
      final b = await repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 9, 12),
        pose: photoPoseBack,
        note: '   ',
      );

      expect(a.pose, photoPoseSide);
      expect(a.note, '朝・空腹時');
      expect(b.pose, photoPoseBack);
      expect(b.note, isNull);
    });

    test('向きが正しくない時は、追加できず、画像ファイルも作られない', () async {
      await expectLater(
        repo.addPhoto(
          source: dummyImage(),
          takenAt: DateTime(2026, 8, 1),
          pose: 'top',
        ),
        throwsArgumentError,
      );

      expect(await repo.loadPhotos(), isEmpty);
      expect(photoDir.existsSync(), isFalse);
    });

    test('元の画像ファイルが見つからない時は、追加できず、DBにも入らない', () async {
      final missing = File(p.join(pickedDir.path, 'none.jpg'));

      await expectLater(
        repo.addPhoto(source: missing, takenAt: DateTime(2026, 8, 1)),
        throwsArgumentError,
      );

      expect(await repo.loadPhotos(), isEmpty);
    });

    test('続けて何枚追加しても、ファイル名はぶつからない', () async {
      final names = <String>{};
      for (var i = 0; i < 20; i++) {
        final photo = await repo.addPhoto(
          source: dummyImage(),
          takenAt: DateTime(2026, 8, 1),
        );
        names.add(photo.fileName);
      }

      expect(names, hasLength(20));
      expect(photoDir.listSync(), hasLength(20));
    });

    test('拡張子は元の画像のものを引き継ぎ(小文字にそろえる)、読めない形なら .jpg にする', () async {
      final png = await repo.addPhoto(
        source: dummyImage(name: 'b.PNG'),
        takenAt: DateTime(2026, 8, 1),
      );
      final none = await repo.addPhoto(
        source: dummyImage(name: 'noext'),
        takenAt: DateTime(2026, 8, 1),
      );

      expect(p.extension(png.fileName), '.png');
      expect(p.extension(none.fileName), '.jpg');
    });
  });

  group('一覧', () {
    test('新しい日付が先に並ぶ。同じ日は、後から追加したものが先', () async {
      final oldest = await repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 8, 1),
      );
      final newest = await repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 9, 11),
      );
      final sameDayFirst = await repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 8, 20),
      );
      final sameDaySecond = await repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 8, 20),
      );

      final ids = (await repo.loadPhotos()).map((e) => e.id).toList();

      expect(ids, [newest.id, sameDaySecond.id, sameDayFirst.id, oldest.id]);
    });

    test('追加・削除のたびに、一覧の変化が届く(画面が自動で更新される)', () async {
      final lengths = <int>[];
      final subscription = repo.watchPhotos().listen(
        (list) => lengths.add(list.length),
      );

      Future<void> until(bool Function() done) async {
        for (var i = 0; i < 100 && !done(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }

      await until(() => lengths.isNotEmpty);
      final photo = await repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 8, 1),
      );
      await until(() => lengths.length >= 2);
      await repo.deletePhoto(photo.id);
      await until(() => lengths.length >= 3);
      await subscription.cancel();

      expect(lengths, [0, 1, 0]);
    });
  });

  group('削除', () {
    test('削除すると、DBの行と画像ファイルの両方が消える(ほかの写真は残る)', () async {
      final target = await repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 8, 1),
      );
      final other = await repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 8, 2),
      );

      await repo.deletePhoto(target.id);

      expect(repo.fileOf(target).existsSync(), isFalse);
      expect(repo.fileOf(other).existsSync(), isTrue);
      final rest = await repo.loadPhotos();
      expect(rest.map((e) => e.id), [other.id]);
    });

    test('画像ファイルが既に無くても、削除できる', () async {
      final photo = await repo.addPhoto(
        source: dummyImage(),
        takenAt: DateTime(2026, 8, 1),
      );
      repo.fileOf(photo).deleteSync();

      await repo.deletePhoto(photo.id);

      expect(await repo.loadPhotos(), isEmpty);
    });

    test('存在しない番号を削除しても、エラーにならない', () async {
      await repo.deletePhoto(9999);

      expect(await repo.loadPhotos(), isEmpty);
    });
  });

  group('写真が使っている容量', () {
    // 指定した大きさの、ダミーの画像ファイル。
    File sizedImage(int bytes) {
      counter++;
      final file = File(p.join(pickedDir.path, 'big_$counter.jpg'));
      file.writeAsBytesSync(List.filled(bytes, 0xAB));
      return file;
    }

    test('写真の枚数と、画像ファイルの合計の大きさを数える', () async {
      await repo.addPhoto(
        source: sizedImage(1000),
        takenAt: DateTime(2026, 8, 1),
      );
      await repo.addPhoto(
        source: sizedImage(2500),
        takenAt: DateTime(2026, 8, 2),
      );

      final usage = await repo.measureUsage(await repo.loadPhotos());

      expect(usage.count, 2);
      expect(usage.bytes, 3500);
    });

    test('画像ファイルが無い写真は、大きさ0として数える', () async {
      final a = await repo.addPhoto(
        source: sizedImage(1000),
        takenAt: DateTime(2026, 8, 1),
      );
      await repo.addPhoto(
        source: sizedImage(500),
        takenAt: DateTime(2026, 8, 2),
      );
      repo.fileOf(a).deleteSync();

      final usage = await repo.measureUsage(await repo.loadPhotos());

      expect(usage.count, 2);
      expect(usage.bytes, 500);
    });

    test('写真が無ければ、0枚・0', () async {
      final usage = await repo.measureUsage([]);

      expect(usage.count, 0);
      expect(usage.bytes, 0);
    });

    test('大きさの表示: 1MB未満・小数1桁・整数・GB', () {
      const mb = 1024 * 1024;
      expect(photoSizeLabel(0), '1MB未満');
      expect(photoSizeLabel(mb - 1), '1MB未満');
      expect(photoSizeLabel(mb), '約1.0MB');
      expect(photoSizeLabel((1.5 * mb).round()), '約1.5MB');
      expect(photoSizeLabel(15 * mb), '約15MB');
      expect(photoSizeLabel(250 * mb), '約250MB');
      expect(photoSizeLabel(1536 * mb), '約1.5GB');
    });

    test('「48枚・約15MB」の形で表示する', () {
      const mb = 1024 * 1024;

      expect(
        photoUsageLabel(const PhotoUsage(count: 48, bytes: 15 * mb)),
        '48枚・約15MB',
      );
      expect(photoUsageLabel(const PhotoUsage(count: 0, bytes: 0)), '0枚・1MB未満');
    });

    test('お知らせを出すしきい値は200MB', () {
      expect(photoUsageNoticeBytes, 200 * 1024 * 1024);
    });
  });

  group('保存できなかった理由', () {
    test('空き容量の不足(エラー番号28・112)は、容量不足と判定する', () {
      expect(
        isNoSpaceError(
          const FileSystemException('write failed', 'a.jpg', OSError('', 28)),
        ),
        isTrue,
      );
      expect(
        isNoSpaceError(
          const FileSystemException('write failed', 'a.jpg', OSError('', 112)),
        ),
        isTrue,
      );
    });

    test('それ以外のエラーは、容量不足としない', () {
      expect(
        isNoSpaceError(
          const FileSystemException('denied', 'a.jpg', OSError('', 13)),
        ),
        isFalse,
      );
      expect(isNoSpaceError(const FileSystemException('x')), isFalse);
      expect(isNoSpaceError(StateError('x')), isFalse);
    });
  });

  group('撮影・選択の一時コピーの後片付け', () {
    test('一時フォルダの中のファイルは、消す', () async {
      final temp = dummyImage(); // pickedDir の中
      await deleteTemporaryCopy(temp, [pickedDir]);

      expect(temp.existsSync(), isFalse);
    });

    test('一時フォルダの外のファイルは、消さない(元の写真を、勝手に消さない)', () async {
      final elsewhere = Directory(p.join(root.path, 'pictures'))..createSync();
      final original = File(p.join(elsewhere.path, 'mine.jpg'))
        ..writeAsBytesSync([1, 2, 3]);

      await deleteTemporaryCopy(original, [pickedDir]);

      expect(original.existsSync(), isTrue);
    });

    test('一時フォルダそのものや、名前だけが似たフォルダのファイルは、消さない', () async {
      final lookalike = Directory(p.join(root.path, 'picked_other'))
        ..createSync();
      final file = File(p.join(lookalike.path, 'a.jpg'))
        ..writeAsBytesSync([1, 2, 3]);

      await deleteTemporaryCopy(file, [pickedDir]);

      expect(file.existsSync(), isTrue);
    });

    test('ファイルが既に無くても、エラーにしない', () async {
      final missing = File(p.join(pickedDir.path, 'none.jpg'));

      await deleteTemporaryCopy(missing, [pickedDir]);
    });
  });

  test('向きの表示名', () {
    expect(photoPoseLabel(photoPoseFront), '正面');
    expect(photoPoseLabel(photoPoseSide), '横');
    expect(photoPoseLabel(photoPoseBack), '背中');
  });
}
