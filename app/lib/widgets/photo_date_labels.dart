// 進捗写真の画面で使う、日付の表示。

// 一覧のタイルに出す短い日付(例: 11/20)。
String photoShortDate(DateTime d) => '${d.month}/${d.day}';

// 拡大表示・追加の入力シートに出す日付(例: 2026年11月20日)。
String photoFullDate(DateTime d) => '${d.year}年${d.month}月${d.day}日';
