import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;

import '../data/body_measurement_repository.dart';
import '../data/photo_comparison.dart';
import '../data/photo_source.dart';
import '../data/progress_photo_repository.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';
import '../widgets/photo_comparison_card.dart';
import '../widgets/photo_date_labels.dart';
import '../widgets/photo_details_sheet.dart';
import '../widgets/photo_tiles.dart';
import '../widgets/photo_usage_notice.dart';
import 'photo_pair_picker_screen.dart';
import 'photo_viewer_screen.dart';

// --- 進捗写真画面 ---
//
// docs/design/README.md「9. 進捗写真」に対応。体の写真を、日付つきで時系列に残す。
// この画面では、比較カード(最初・前回・最新、または自分で選んだ2枚との比較)、写真の一覧(3列)、
// 追加・拡大表示・削除を扱う。写真は削除しない限り端末にたまり続けるので、写真の枚数と合計の大きさを
// 「すべての写真」の見出しに出し、一定量を超えたら、閉じられるお知らせを出す。
//
// 写真の保存・削除は ProgressPhotoRepository、写真の取得(カメラ/端末から選ぶ)は PhotoSource に任せる。
// 画面は、この2つを通して使うだけにして、テストではダミーに差し替えられるようにしている
// (photoSource・photoDirectory・tempDirectories・usageNoticeBytes は、テスト用の差し替え口。
//  普段は指定しない)。
class ProgressPhotosScreen extends StatefulWidget {
  const ProgressPhotosScreen({
    super.key,
    required this.database,
    this.photoSource,
    this.photoDirectory,
    this.tempDirectories,
    this.usageNoticeBytes = photoUsageNoticeBytes,
  });

  final AppDatabase database;

  // 写真を取ってくる部分。指定しなければ、実際の端末用(image_picker)を使う。
  final PhotoSource? photoSource;

  // 画像ファイルの保存先。指定しなければ、アプリ専用の保存場所を使う。
  final Directory? photoDirectory;

  // 保存が終わったあとに、一時コピーを消す対象のフォルダ(この中のファイルだけを消す)。
  // 指定しなければ、システムの一時フォルダを使う。
  final List<Directory>? tempDirectories;

  // 写真の合計がこの大きさ(バイト)以上になったら、お知らせを出す。
  final int usageNoticeBytes;

  @override
  State<ProgressPhotosScreen> createState() => _ProgressPhotosScreenState();
}

class _ProgressPhotosScreenState extends State<ProgressPhotosScreen> {
  late final PhotoSource _source =
      widget.photoSource ?? ImagePickerPhotoSource();

  ProgressPhotoRepository? _repo;
  Stream<_PhotosData>? _photos;
  Object? _error;

  // 容量のお知らせを閉じたか。この画面を開いている間だけ覚える(次に開くと、また出る)。
  bool _noticeDismissed = false;

  // 体重の記録(比較カードで、写真の日付の時点の体重を出すために使う)。
  late final Stream<List<BodyMeasurement>> _measurements =
      BodyMeasurementRepository(widget.database).watchNewestFirst();

  @override
  void initState() {
    super.initState();
    _open();
  }

  // 保存場所(フォルダ)が決まってから、写真の一覧を読み込み始める。
  Future<void> _open() async {
    try {
      final dir = widget.photoDirectory ?? await defaultPhotoDirectory();
      final repo = ProgressPhotoRepository(widget.database, dir);
      if (!mounted) return;
      setState(() {
        _repo = repo;
        // 写真の一覧が変わるたびに、枚数と合計の大きさも数え直す。
        _photos = repo.watchPhotos().asyncMap(
          (list) async =>
              _PhotosData(list: list, usage: await repo.measureUsage(list)),
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // 「＋」: 取り方を選ぶ → 写真を取る → 日付・向き・メモを入れる → 保存。
  Future<void> _addPhoto(ProgressPhotoRepository repo) async {
    final origin = await showModalBottomSheet<PhotoOrigin>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('カメラで撮る'),
              onTap: () => Navigator.pop(context, PhotoOrigin.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('端末の写真から選ぶ'),
              onTap: () => Navigator.pop(context, PhotoOrigin.gallery),
            ),
          ],
        ),
      ),
    );
    if (origin == null || !mounted) return;

    File? picked;
    try {
      picked = await _source.pick(origin);
    } on PlatformException {
      if (!mounted) return;
      _showMessage('カメラや写真を使えませんでした。端末の設定で、このアプリに許可されているか確認してください');
      return;
    }
    // 選ぶのをやめた時は、何もしない。
    if (picked == null || !mounted) return;

    final file = picked;
    final details = await showModalBottomSheet<PhotoDetails>(
      context: context,
      isScrollControlled: true,
      builder: (context) => PhotoDetailsSheet(file: file),
    );
    if (details == null || !mounted) return;

    try {
      await repo.addPhoto(
        source: file,
        takenAt: details.takenAt,
        pose: details.pose,
        note: details.note,
      );
    } catch (e) {
      if (!mounted) return;
      _showMessage(
        isNoSpaceError(e)
            ? '端末の空き容量が足りない可能性があります。不要な写真やアプリを整理してから、もう一度お試しください'
            : '写真を保存できませんでした',
      );
      return;
    }

    // 保存できたら、撮影・選択の時にできた一時コピーを消す(一時フォルダの中のファイルだけ)。
    // アプリ内で写真を削除しても、一時コピーが端末に残り続けないようにするため。
    await deleteTemporaryCopy(
      file,
      widget.tempDirectories ?? await defaultTemporaryDirectories(),
    );
  }

  void _openPhoto(ProgressPhotoRepository repo, ProgressPhoto photo) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoViewerScreen(repo: repo, photo: photo),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('進捗写真')),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_error != null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('写真の保存場所を開けませんでした', textAlign: TextAlign.center),
        ),
      );
    }
    final repo = _repo;
    final photos = _photos;
    if (repo == null || photos == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return StreamBuilder<_PhotosData>(
      stream: photos,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = data.list;
        final usage = data.usage;
        final showNotice =
            usage.bytes >= widget.usageNoticeBytes && !_noticeDismissed;
        // お知らせ・比較カード・「すべての写真」の見出し・写真の一覧を、1つのスクロールにまとめる。
        return CustomScrollView(
          slivers: [
            if (list.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Text(
                    'まだ写真がありません。「＋」から、撮影するか、端末の写真を選んで追加できます。',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textTertiary,
                    ),
                  ),
                ),
              ),
            if (showNotice)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: PhotoUsageNotice(
                    usage: usage,
                    onDismiss: () => setState(() => _noticeDismissed = true),
                  ),
                ),
              ),
            if (list.isNotEmpty) ...[
              // 比較カード: 写真の日付の時点の体重も出すので、体重の記録の変化も受け取る。
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: StreamBuilder<List<BodyMeasurement>>(
                    stream: _measurements,
                    builder: (context, measurements) => PhotoComparisonCard(
                      comparison: buildPhotoComparison(
                        photos: list,
                        measurements: measurements.data ?? const [],
                      ),
                      photos: list,
                      measurements: measurements.data ?? const [],
                      fileOf: repo.fileOf,
                      onOpenPhoto: (photo) => _openPhoto(repo, photo),
                      onPickPair: (initialIds) => Navigator.push<List<int>>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PhotoPairPickerScreen(
                            photos: list,
                            fileOf: repo.fileOf,
                            initialIds: initialIds,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // 「すべての写真」の見出し。右に、写真の枚数と合計の大きさ(例: 48枚・約15MB)。
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'すべての写真',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        photoUsageLabel(usage),
                        key: const Key('usage-label'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 3 / 4,
                ),
                // 最後の1マスは、写真を追加する「＋」。
                itemCount: list.length + 1,
                itemBuilder: (context, index) {
                  if (index == list.length) {
                    return AddPhotoTile(onTap: () => _addPhoto(repo));
                  }
                  final photo = list[index];
                  return PhotoTile(
                    file: repo.fileOf(photo),
                    label:
                        '${photoShortDate(photo.takenAt)} ${photoPoseLabel(photo.pose)}',
                    onTap: () => _openPhoto(repo, photo),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

// 一覧に出す内容: 写真の一覧と、その枚数・合計の大きさ。
class _PhotosData {
  const _PhotosData({required this.list, required this.usage});

  final List<ProgressPhoto> list;
  final PhotoUsage usage;
}
