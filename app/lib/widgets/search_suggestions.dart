import 'package:flutter/material.dart';

import '../data/food_suggest.dart';

// --- 検索の予測候補(チップ) ---
//
// 検索欄に入力中の言葉 [query] に合う候補を、タップできるチップで横に並べる。
// タップすると、その言葉で検索し直す(onSelected に候補の言葉が渡る)。
// 候補が無い時は何も表示しない。
class SearchSuggestions extends StatelessWidget {
  const SearchSuggestions({
    super.key,
    required this.query,
    required this.onSelected,
    this.extraTerms = const [],
  });

  final String query;
  final ValueChanged<String> onSelected;

  // 候補に加えたい言葉(自分で登録した食品の名前など)。
  final List<String> extraTerms;

  @override
  Widget build(BuildContext context) {
    final terms = suggestSearchTerms(query, extraTerms: extraTerms);
    if (terms.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 0,
        children: [
          for (final term in terms)
            ActionChip(
              label: Text(term),
              visualDensity: VisualDensity.compact,
              onPressed: () => onSelected(term),
            ),
        ],
      ),
    );
  }
}
