import 'dart:io';

import 'package:drift/drift.dart'
    show OrderingMode, OrderingTerm, SimpleSelectStatement, Value;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/app_database.dart';

// --- 進捗写真の読み書きをまとめた層 ---
//
// 写真は「画像ファイル」と「DBの1行(日付・向き・メモ・ファイル名)」の2つで1セット。
// 画面側がファイルとDBの両方を気にしなくて済むように、追加・削除の時に
// 両方をそろえて扱う処理を、このクラスに集約している。
//
// 画像ファイルは、アプリ専用のフォルダ(photoDir)にだけ保存する。
// 端末のギャラリー(写真アプリ)には保存しない。体の写真は、他のアプリから
// 見えない場所に置くため。

// 写真の向き(progress_photos.pose)の値。
const photoPoseFront = 'front'; // 正面
const photoPoseSide = 'side'; // 横
const photoPoseBack = 'back'; // 背中

// 選べる向きの一覧(画面の表示順)。
const photoPoses = [photoPoseFront, photoPoseSide, photoPoseBack];

// 向きの表示名。
String photoPoseLabel(String pose) {
  switch (pose) {
    case photoPoseFront:
      return '正面';
    case photoPoseSide:
      return '横';
    case photoPoseBack:
      return '背中';
    default:
      return pose;
  }
}

// 写真を保存するフォルダ。アプリ専用の保存場所の中の `progress_photos`。
// 実際に作るのは、最初の写真を追加する時(addPhoto)。
Future<Directory> defaultPhotoDirectory() async {
  final base = await getApplicationDocumentsDirectory();
  return Directory(p.join(base.path, 'progress_photos'));
}

// --- 写真が使っている容量の目安 ---
//
// 写真は、削除しない限り端末に残り続けて、たまっていく。容量を使いすぎていないかが分かるように、
// 写真の枚数と合計の大きさを数えて、一定量を超えたら、画面でお知らせする。
// (自動では消さない。写真は成長の記録そのものなので、消すかどうかは、利用者が決める。)

// お知らせを出す、写真の合計の大きさ(200MB)。保存する写真は、1枚が約0.15〜0.35MBなので、
// 約600〜1,300枚。週に3枚撮る人で、数年分にあたる。
const photoUsageNoticeBytes = 200 * 1024 * 1024;

// 写真の枚数と、合計の大きさ(バイト)。
class PhotoUsage {
  const PhotoUsage({required this.count, required this.bytes});

  final int count;
  final int bytes;
}

// 大きさの表示(例: 「約1.5MB」「約15MB」「約1.2GB」)。1MBに満たない時は「1MB未満」。
String photoSizeLabel(int bytes) {
  const mb = 1024 * 1024;
  if (bytes < mb) return '1MB未満';
  final inMb = bytes / mb;
  if (inMb >= 1024) return '約${(inMb / 1024).toStringAsFixed(1)}GB';
  return inMb < 10 ? '約${inMb.toStringAsFixed(1)}MB' : '約${inMb.round()}MB';
}

// 「48枚・約15MB」のような表示。
String photoUsageLabel(PhotoUsage usage) =>
    '${usage.count}枚・${photoSizeLabel(usage.bytes)}';

// 写真を保存できなかった理由が、端末の空き容量の不足か。
// (AndroidとiPhoneのエラー番号は28=ENOSPC、Windowsは112=ERROR_DISK_FULL)
bool isNoSpaceError(Object error) {
  if (error is! FileSystemException) return false;
  final code = error.osError?.errorCode;
  return code == 28 || code == 112;
}

// カメラで撮った時・端末の写真を選んだ時に、システムが作る「一時コピー」を探す場所。
// 一時フォルダの中のファイルだけを、あとで消す対象にする。
Future<List<Directory>> defaultTemporaryDirectories() async {
  final dirs = <Directory>[Directory.systemTemp];
  try {
    dirs.add(await getTemporaryDirectory());
  } catch (_) {
    // 取得できない環境(テストなど)では、systemTemp だけを使う。
  }
  return dirs;
}

// 保存が終わったあとに、一時コピーを消す。アプリ内で写真を削除しても、一時コピーが端末に残り続けて、
// 体の写真が消えない、という状態を防ぐ。
//
// 一時フォルダ(tempDirs)の中のファイルだけを消す。パソコンのように、元の写真のファイルそのものが
// 返ってくる環境では、消さない(利用者の元の写真を、勝手に消さないため)。
// 消せなくても、写真の保存には影響しないので、エラーにしない。
Future<void> deleteTemporaryCopy(File file, List<Directory> tempDirs) async {
  try {
    final path = p.normalize(file.absolute.path);
    final inTemp = tempDirs.any(
      (dir) => p.isWithin(p.normalize(dir.absolute.path), path),
    );
    if (!inTemp) return;
    if (await file.exists()) await file.delete();
  } catch (_) {
    // 無視する。
  }
}

class ProgressPhotoRepository {
  ProgressPhotoRepository(this.db, this.photoDir);

  final AppDatabase db;

  // 画像ファイルを保存するフォルダ。テストでは、使い捨ての一時フォルダを渡す。
  final Directory photoDir;

  // 同じ瞬間に2枚追加してもファイル名がぶつからないようにするための連番。
  static int _sequence = 0;

  // 写真を1枚追加する。
  //
  // source の画像を、アプリ専用のフォルダにコピーして、DBに1行追加する。
  // source(カメラや写真アプリから受け取った一時ファイル)は、そのまま残す。
  // DBへの保存に失敗した時は、コピーしたファイルも消す(ファイルだけが残るのを防ぐ)。
  Future<ProgressPhoto> addPhoto({
    required File source,
    required DateTime takenAt,
    String pose = photoPoseFront,
    String? note,
  }) async {
    if (!photoPoses.contains(pose)) {
      throw ArgumentError.value(
        pose,
        'pose',
        '写真の向きは front / side / back のどれかです',
      );
    }
    if (!await source.exists()) {
      throw ArgumentError.value(source.path, 'source', '写真のファイルが見つかりません');
    }

    await photoDir.create(recursive: true);
    final fileName = _newFileName(source.path);
    final saved = await source.copy(p.join(photoDir.path, fileName));

    try {
      final trimmedNote = note?.trim();
      final id = await db
          .into(db.progressPhotos)
          .insert(
            ProgressPhotosCompanion.insert(
              takenAt: takenAt,
              pose: Value(pose),
              fileName: fileName,
              note: Value(
                (trimmedNote == null || trimmedNote.isEmpty)
                    ? null
                    : trimmedNote,
              ),
            ),
          );
      return await (db.select(
        db.progressPhotos,
      )..where((t) => t.id.equals(id))).getSingle();
    } catch (_) {
      if (await saved.exists()) {
        await saved.delete();
      }
      rethrow;
    }
  }

  // 写真の一覧(新しい日付が先。同じ日は、後から追加したものが先)。
  Future<List<ProgressPhoto>> loadPhotos() => _newestFirst().get();

  // 一覧の変化を受け取る版。追加・削除のたびに、画面が自動で更新される。
  Stream<List<ProgressPhoto>> watchPhotos() => _newestFirst().watch();

  // 写真の画像ファイル。
  File fileOf(ProgressPhoto photo) =>
      File(p.join(photoDir.path, photo.fileName));

  // 写真の枚数と、画像ファイルの合計の大きさ。画像ファイルが無い写真は、大きさ0として数える。
  Future<PhotoUsage> measureUsage(List<ProgressPhoto> photos) async {
    var bytes = 0;
    for (final photo in photos) {
      try {
        bytes += await fileOf(photo).length();
      } on FileSystemException {
        // 画像ファイルが無い時は、0として数える。
      }
    }
    return PhotoUsage(count: photos.length, bytes: bytes);
  }

  // 写真を削除する。画像ファイルと、DBの行の両方を消す。
  // 画像ファイルが既に無くても、エラーにしない。
  //
  // 先に画像ファイルを消し、消せてからDBの行を消す。ファイルが消せなかった時(例: 他の処理が
  // 使っている最中)は、エラーにして、行を残す。逆の順番だと、行だけが消えて、体の写真の
  // ファイルが端末に残り続けてしまい、利用者からは、消す手段も無くなるため。
  Future<void> deletePhoto(int id) async {
    final row = await (db.select(
      db.progressPhotos,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return;

    final file = fileOf(row);
    if (await file.exists()) {
      await file.delete();
    }
    await (db.delete(db.progressPhotos)..where((t) => t.id.equals(id))).go();
  }

  SimpleSelectStatement<$ProgressPhotosTable, ProgressPhoto> _newestFirst() {
    return db.select(db.progressPhotos)..orderBy([
      (t) => OrderingTerm(expression: t.takenAt, mode: OrderingMode.desc),
      (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
    ]);
  }

  // 保存用の新しいファイル名。拡張子は元の画像のものを引き継ぐ(読めない形なら .jpg)。
  static String _newFileName(String sourcePath) {
    var ext = p.extension(sourcePath).toLowerCase();
    if (!RegExp(r'^\.[a-z0-9]{1,5}$').hasMatch(ext)) {
      ext = '.jpg';
    }
    _sequence++;
    return '${DateTime.now().microsecondsSinceEpoch}_$_sequence$ext';
  }
}
