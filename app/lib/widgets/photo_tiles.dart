import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'photo_image.dart';

// 進捗写真の一覧(3列)に並べる、タイル2種類。

// 写真1枚のタイル。下に、日付と向き(例: 11/20 正面)を重ねて出す。
class PhotoTile extends StatelessWidget {
  const PhotoTile({
    super.key,
    required this.file,
    required this.label,
    required this.onTap,
  });

  final File file;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          fit: StackFit.expand,
          children: [
            PhotoImage(file: file, fit: BoxFit.cover, cacheWidth: 360),
            // 日付と向きの文字が、どんな写真の上でも読めるように、下に薄い影を敷く。
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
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
          ],
        ),
      ),
    );
  }
}

// 一覧の最後に置く、写真を追加する「＋」のタイル。
class AddPhotoTile extends StatelessWidget {
  const AddPhotoTile({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '写真を追加',
      child: InkWell(
        key: const Key('add-photo-tile'),
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.strongOutline),
          ),
          child: const Center(
            child: Icon(Icons.add, size: 28, color: AppColors.textTertiary),
          ),
        ),
      ),
    );
  }
}
