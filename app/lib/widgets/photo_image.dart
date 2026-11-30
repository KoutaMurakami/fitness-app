import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

// 進捗写真の画像を表示する(一覧・拡大表示・比較で共通)。
// 読み込めない時(ファイルが無い・壊れている)は、代わりの印を出す。
class PhotoImage extends StatelessWidget {
  const PhotoImage({
    super.key,
    required this.file,
    required this.fit,
    this.cacheWidth,
  });

  final File file;
  final BoxFit fit;

  // 一覧では、縮小して読み込んで、メモリを節約する(拡大表示では指定しない)。
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) {
    return Image.file(
      file,
      fit: fit,
      cacheWidth: cacheWidth,
      errorBuilder: (context, error, stackTrace) => Container(
        color: AppColors.surfaceVariant,
        alignment: Alignment.center,
        child: const Icon(
          Icons.broken_image_outlined,
          color: AppColors.textTertiary,
        ),
      ),
    );
  }
}
