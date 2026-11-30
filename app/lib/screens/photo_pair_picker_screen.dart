import 'dart:io';

import 'package:flutter/material.dart';

import '../data/progress_photo_repository.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';
import '../widgets/photo_image.dart';

// --- 比べる2枚を選ぶ画面 ---
//
// すべての写真の一覧から、比べたい写真を2枚、タップして選ぶ。
// 向きが違う写真どうしを比べても意味が無いので、1枚目を選ぶと、同じ向きの写真だけが選べるようになる
// (他の向きの写真は、薄く表示して、タップしても選ばれない)。
//
// 2枚選ぶと「比較する」が押せて、押すと、選んだ2枚の写真の番号(id)を返す。
// 2枚選んだ状態で、別の写真をタップすると、先に選んだ方が外れて、新しい方が選ばれる。
class PhotoPairPickerScreen extends StatefulWidget {
  const PhotoPairPickerScreen({
    super.key,
    required this.photos,
    required this.fileOf,
    this.initialIds = const [],
  });

  // 選べる写真の一覧(並び順は、表示したい順)。
  final List<ProgressPhoto> photos;

  // 写真の画像ファイルを返す(ProgressPhotoRepository.fileOf)。
  final File Function(ProgressPhoto photo) fileOf;

  // 最初から選んでおく写真の番号(前に選んだ2枚を、選び直す時に使う)。
  final List<int> initialIds;

  @override
  State<PhotoPairPickerScreen> createState() => _PhotoPairPickerScreenState();
}

class _PhotoPairPickerScreenState extends State<PhotoPairPickerScreen> {
  // 選んだ写真の番号。選んだ順(先に選んだ方が前)。
  late final List<int> _selected = [
    for (final id in widget.initialIds)
      if (widget.photos.any((p) => p.id == id)) id,
  ];

  ProgressPhoto? _byId(int id) {
    for (final p in widget.photos) {
      if (p.id == id) return p;
    }
    return null;
  }

  // 選んだ写真の向き。まだ何も選んでいなければ null(どの向きでも選べる)。
  String? get _pose => _selected.isEmpty ? null : _byId(_selected.first)?.pose;

  bool _isSelectable(ProgressPhoto photo) =>
      _pose == null || photo.pose == _pose;

  void _toggle(ProgressPhoto photo) {
    setState(() {
      if (_selected.contains(photo.id)) {
        _selected.remove(photo.id);
      } else if (_isSelectable(photo)) {
        // 2枚選んでいる時は、先に選んだ方を外して、新しい方を選ぶ。
        if (_selected.length >= 2) _selected.removeAt(0);
        _selected.add(photo.id);
      }
    });
  }

  String get _guide {
    final pose = _pose;
    if (_selected.isEmpty) return '同じ向きの写真を、2枚選んでください。';
    if (_selected.length == 1) {
      return '「${photoPoseLabel(pose!)}」の写真から、もう1枚選んでください。';
    }
    return '2枚選べました。「比較する」を押してください。';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('比べる2枚を選ぶ')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _guide,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textTertiary,
                ),
              ),
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 3 / 4,
              ),
              itemCount: widget.photos.length,
              itemBuilder: (context, index) {
                final photo = widget.photos[index];
                final order = _selected.indexOf(photo.id);
                return _PickTile(
                  file: widget.fileOf(photo),
                  label:
                      '${photo.takenAt.month}/${photo.takenAt.day} ${photoPoseLabel(photo.pose)}',
                  order: order < 0 ? null : order + 1,
                  enabled: _isSelectable(photo),
                  onTap: () => _toggle(photo),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('pick-compare-button'),
                  onPressed: _selected.length == 2
                      ? () => Navigator.pop(context, List<int>.of(_selected))
                      : null,
                  child: const Text('比較する'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({
    required this.file,
    required this.label,
    required this.order,
    required this.enabled,
    required this.onTap,
  });

  final File file;
  final String label;

  // 選んだ順の番号(1か2)。選んでいなければ null。
  final int? order;

  // 選べる写真か(1枚目と違う向きの写真は、選べない)。
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final selected = order != null;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: enabled || selected ? onTap : null,
      child: Opacity(
        opacity: enabled || selected ? 1 : 0.35,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.primary : Colors.transparent,
              width: 3,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Stack(
              fit: StackFit.expand,
              children: [
                PhotoImage(file: file, fit: BoxFit.cover, cacheWidth: 360),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.6),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (selected)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '$order',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
