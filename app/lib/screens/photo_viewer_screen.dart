import 'package:flutter/material.dart';

import '../data/progress_photo_repository.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';
import '../widgets/photo_date_labels.dart';
import '../widgets/photo_image.dart';

// 写真1枚の拡大表示。日付・向き・メモと、削除。
class PhotoViewerScreen extends StatelessWidget {
  const PhotoViewerScreen({super.key, required this.repo, required this.photo});

  final ProgressPhotoRepository repo;
  final ProgressPhoto photo;

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('この写真を削除しますか?'),
        content: const Text('写真のデータも、この端末から削除されます。元に戻せません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await repo.deletePhoto(photo.id);
    } catch (_) {
      // 画像ファイルを消せなかった時。写真は、そのまま残っている。
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('写真を削除できませんでした')));
      return;
    }
    if (!context.mounted) return;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final note = photo.note;
    return Scaffold(
      appBar: AppBar(
        title: Text(photoFullDate(photo.takenAt)),
        actions: [
          IconButton(
            key: const Key('delete-photo'),
            tooltip: '削除',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmDelete(context),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: InteractiveViewer(
              child: Center(
                child: PhotoImage(
                  file: repo.fileOf(photo),
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          Container(
            width: double.infinity,
            color: AppColors.surface,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('向き: ${photoPoseLabel(photo.pose)}'),
                if (note != null) Text('メモ: $note'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
