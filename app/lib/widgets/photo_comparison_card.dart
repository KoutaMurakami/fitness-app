import 'dart:io';

import 'package:flutter/material.dart';

import '../data/photo_comparison.dart';
import '../data/progress_photo_repository.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';
import 'photo_image.dart';

// --- 進捗写真の比較カード(2枚ずつ切り替える案) ---
//
// 最新の写真と同じ向きの写真から、「最初 ↔ 最新」と「前回 ↔ 最新」を、ボタンで切り替えて見せる。
// 3つ目の「選んだ2枚」では、自分で選んだ2枚(同じ向きの写真だけ選べる)を見せる。
// どの写真を比べるか・体重・増減・日数は、photo_comparison.dart の計算結果をそのまま使う。
// 2枚を大きく並べるので、体の変化を、はっきり見比べられる。
//
// comparison が null の時は、比べられない(同じ向きの写真が2枚未満)ので、案内だけを出す。

// 比べ方。
enum _Mode {
  firstLatest, // 最初 ↔ 最新
  previousLatest, // 前回 ↔ 最新
  custom, // 自分で選んだ2枚
}

class PhotoComparisonCard extends StatefulWidget {
  const PhotoComparisonCard({
    super.key,
    required this.comparison,
    required this.photos,
    required this.measurements,
    required this.fileOf,
    required this.onOpenPhoto,
    required this.onPickPair,
  });

  final PhotoComparison? comparison;

  // すべての写真と体重の記録(「選んだ2枚」の変化を計算するために使う)。
  final List<ProgressPhoto> photos;
  final List<BodyMeasurement> measurements;

  // 写真の画像ファイルを返す(ProgressPhotoRepository.fileOf)。
  final File Function(ProgressPhoto photo) fileOf;

  // 写真をタップした時(拡大表示を開く)。
  final void Function(ProgressPhoto photo) onOpenPhoto;

  // 「比べる2枚を選ぶ」画面を開いて、選んだ2枚の番号(id)を受け取る。やめた時は null。
  // 引数は、最初から選んでおく写真の番号(前に選んだ2枚)。
  final Future<List<int>?> Function(List<int> initialIds) onPickPair;

  @override
  State<PhotoComparisonCard> createState() => _PhotoComparisonCardState();
}

class _PhotoComparisonCardState extends State<PhotoComparisonCard> {
  _Mode _mode = _Mode.firstLatest;

  // 自分で選んだ2枚の写真の番号。選んでいなければ null。この画面を開いている間だけ覚える。
  List<int>? _customIds;

  ProgressPhoto? _photoById(int id) {
    for (final p in widget.photos) {
      if (p.id == id) return p;
    }
    return null;
  }

  // 選んだ2枚の間の変化。選んでいない時・選んだ写真が削除された時は null。
  ComparisonStep? _customStep() {
    final ids = _customIds;
    if (ids == null) return null;
    final a = _photoById(ids[0]);
    final b = _photoById(ids[1]);
    if (a == null || b == null) return null;
    return buildStepBetween(a: a, b: b, measurements: widget.measurements);
  }

  Future<void> _selectMode(_Mode mode) async {
    if (mode == _Mode.custom && _customStep() == null) {
      // まだ2枚を選んでいない時は、そのまま選ぶ画面を開く。やめたら、元の比べ方のまま。
      await _pickPair();
      return;
    }
    setState(() => _mode = mode);
  }

  // 選ぶ画面を開いて、選んだ2枚で「選んだ2枚」の比べ方にする。
  Future<void> _pickPair() async {
    final ids = await widget.onPickPair(_customIds ?? const []);
    if (ids == null || !mounted) return;
    setState(() {
      _customIds = ids;
      _mode = _Mode.custom;
    });
  }

  @override
  Widget build(BuildContext context) {
    final comparison = widget.comparison;
    if (comparison == null) {
      return const _Frame(
        child: Text(
          '同じ向きの写真が2枚以上になると、最初と最新の写真を並べて比べられます。',
          style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
        ),
      );
    }

    // 前回が無い(同じ向きが2枚だけ)時は、「前回 ↔ 最新」は出さない。
    final hasPrevious = comparison.previous != null;
    var mode = _mode;
    if (mode == _Mode.previousLatest && !hasPrevious) {
      mode = _Mode.firstLatest;
    }
    final ComparisonStep? step = switch (mode) {
      _Mode.firstLatest => comparison.firstToLatest,
      _Mode.previousLatest => comparison.previousToLatest,
      _Mode.custom => _customStep(),
    };
    final fromTag = switch (mode) {
      _Mode.firstLatest => '最初',
      _Mode.previousLatest => '前回',
      _Mode.custom => '古い方',
    };
    final toTag = mode == _Mode.custom ? '新しい方' : '最新';

    return _Frame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '比較',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Text(
                '向き: ${photoPoseLabel((step ?? comparison.firstToLatest).from.photo.pose)}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<_Mode>(
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(
                  value: _Mode.firstLatest,
                  label: Text('最初 ↔ 最新'),
                ),
                if (hasPrevious)
                  const ButtonSegment(
                    value: _Mode.previousLatest,
                    label: Text('前回 ↔ 最新'),
                  ),
                const ButtonSegment(value: _Mode.custom, label: Text('選んだ2枚')),
              ],
              selected: {mode},
              onSelectionChanged: (selection) => _selectMode(selection.first),
            ),
          ),
          const SizedBox(height: 12),
          if (step == null)
            // 「選んだ2枚」で、選んだ写真が削除された時。
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  const Text(
                    '比べる2枚を選んでください。',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonal(
                    key: const Key('repick-pair'),
                    onPressed: _pickPair,
                    child: const Text('比べる2枚を選ぶ'),
                  ),
                ],
              ),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _CompareTile(
                    shot: step.from,
                    tag: fromTag,
                    file: widget.fileOf(step.from.photo),
                    onTap: () => widget.onOpenPhoto(step.from.photo),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _CompareTile(
                    shot: step.to,
                    tag: toTag,
                    file: widget.fileOf(step.to.photo),
                    onTap: () => widget.onOpenPhoto(step.to.photo),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _ChangeSummary(step: step),
            if (mode == _Mode.custom)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('repick-pair'),
                  onPressed: _pickPair,
                  child: const Text('2枚を選び直す'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// 比較カードの枠(面の色+1pxの枠。アプリのカードと同じ見た目)。
class _Frame extends StatelessWidget {
  const _Frame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('compare-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.outline),
      ),
      child: child,
    );
  }
}

// 比べる写真1枚(3:4)と、その下の「日付 · 体重」。
class _CompareTile extends StatelessWidget {
  const _CompareTile({
    required this.shot,
    required this.tag,
    required this.file,
    required this.onTap,
  });

  final ComparisonShot shot;
  final String tag; // 「最初」「前回」「最新」
  final File file;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kg = shot.weightKg;
    final date = shot.photo.takenAt;
    final caption = kg == null
        ? '${date.month}/${date.day}'
        : '${date.month}/${date.day} · ${kg.toStringAsFixed(1)}kg';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 3 / 4,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PhotoImage(file: file, fit: BoxFit.cover, cacheWidth: 600),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        tag,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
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
        const SizedBox(height: 6),
        Text(
          caption,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

// 2枚の間の変化(例: 「−1.3kg / 61日間」)。体重が無い時は、日数だけ。
class _ChangeSummary extends StatelessWidget {
  const _ChangeSummary({required this.step});

  final ComparisonStep step;

  @override
  Widget build(BuildContext context) {
    final diff = step.weightDiffKg;
    final text = diff == null
        ? daysLabel(step.days)
        : '${weightDiffLabel(diff)} / ${daysLabel(step.days)}';
    return Container(
      key: const Key('compare-summary'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.trending_flat,
            size: 18,
            color: AppColors.onPrimaryContainer,
          ),
          const SizedBox(width: 8),
          Text(
            text,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}
