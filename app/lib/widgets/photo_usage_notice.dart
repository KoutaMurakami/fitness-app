import 'package:flutter/material.dart';

import '../data/progress_photo_repository.dart';
import '../theme/app_theme.dart';

// 写真の合計が大きくなった時のお知らせ。閉じられる(操作の邪魔をしない、控えめな表示)。
class PhotoUsageNotice extends StatelessWidget {
  const PhotoUsageNotice({
    super.key,
    required this.usage,
    required this.onDismiss,
  });

  final PhotoUsage usage;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('usage-notice'),
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: BoxDecoration(
        color: AppColors.mealContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.info_outline,
              size: 18,
              color: AppColors.mealText,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '写真が${photoSizeLabel(usage.bytes)}になりました(${usage.count}枚)。'
              '端末の空き容量が少ない時は、古い写真の整理をおすすめします。',
              style: const TextStyle(fontSize: 13, color: AppColors.mealText),
            ),
          ),
          IconButton(
            key: const Key('dismiss-usage-notice'),
            tooltip: '閉じる',
            icon: const Icon(Icons.close, size: 18, color: AppColors.mealText),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}
