// 日本食品標準成分表(八訂)増補2023年の「第2章(データ)」xlsx から、
// アプリが使う食品データ(JSON)を作るスクリプト。
//
// 使い方は README.md を参照。依存パッケージは無い(Node.jsだけで動く)。
//   node build_foods_json.js <xlsxを展開したフォルダ> [出力先JSON]
//
// やっていること:
//  1. シート「表全体」(sheet1.xml)から、食品ごとの成分値を読む
//  2. アプリで使う20種類の栄養素だけを取り出す(列の対応は NUTRIENTS を参照)
//  3. 記号つきの値(Tr / - / (推定値))を数値か null に変換する
//  4. 検索しやすいよう食品名を整え、備考の「別名」を取り出す
//  5. よく食べる食品には「1食分」の目安(SERVINGS)を付ける

const fs = require('fs');
const path = require('path');
const { readShared, readSheet } = require('./xlsx_read');

const srcDir = process.argv[2];
const outFile =
  process.argv[3] || path.join(__dirname, '..', '..', 'app', 'assets', 'data', 'foods_mext2023.json');
if (!srcDir) {
  console.error('使い方: node build_foods_json.js <xlsxを展開したフォルダ> [出力先JSON]');
  process.exit(1);
}

// アプリで使う栄養素。key はアプリ側(nutrients.key)と同じコード。
// cols は xlsx の列番号(0始まり)で、先頭が優先、無ければ次の列を使う。
const NUTRIENTS = [
  { key: 'kcal', name: 'エネルギー', unit: 'kcal', cols: [6] },
  { key: 'p', name: 'たんぱく質', unit: 'g', cols: [9, 8] },
  { key: 'f', name: '脂質', unit: 'g', cols: [12, 10] },
  { key: 'c', name: '炭水化物', unit: 'g', cols: [20] },
  { key: 'fib', name: '食物繊維', unit: 'g', cols: [18] },
  { key: 'ca', name: 'カルシウム', unit: 'mg', cols: [25] },
  { key: 'fe', name: '鉄', unit: 'mg', cols: [28] },
  { key: 'vc', name: 'ビタミンC', unit: 'mg', cols: [58] },
  { key: 'vd', name: 'ビタミンD', unit: 'µg', cols: [43] },
  { key: 'mg', name: 'マグネシウム', unit: 'mg', cols: [26] },
  { key: 'zn', name: '亜鉛', unit: 'mg', cols: [29] },
  { key: 'va', name: 'ビタミンA(レチノール活性当量)', unit: 'µg', cols: [42] },
  { key: 'vb1', name: 'ビタミンB1', unit: 'mg', cols: [49] },
  { key: 'vb2', name: 'ビタミンB2', unit: 'mg', cols: [50] },
  { key: 'vb6', name: 'ビタミンB6', unit: 'mg', cols: [53] },
  { key: 'vb12', name: 'ビタミンB12', unit: 'µg', cols: [54] },
  { key: 'fol', name: '葉酸', unit: 'µg', cols: [55] },
  { key: 've', name: 'ビタミンE(α-トコフェロール)', unit: 'mg', cols: [44] },
  { key: 'vk', name: 'ビタミンK', unit: 'µg', cols: [48] },
  { key: 'k', name: 'カリウム', unit: 'mg', cols: [24] },
];

// 食品群コード → 名前(xlsxのシート名と同じ)
const GROUPS = {
  '01': '穀類', '02': 'いも及びでん粉類', '03': '砂糖及び甘味類', '04': '豆類',
  '05': '種実類', '06': '野菜類', '07': '果実類', '08': 'きのこ類', '09': '藻類',
  '10': '魚介類', '11': '肉類', '12': '卵類', '13': '乳類', '14': '油脂類',
  '15': '菓子類', '16': 'し好飲料類', '17': '調味料及び香辛料類', '18': '調理済み流通食品類',
};

// 「1食分」の目安。成分表は100gあたりの値だけなので、よく食べる食品だけ手で用意する。
// [食品番号, 表示, グラム数]。それ以外の食品は「100g」になる。
// ※ グラム数は一般的な目安量で、成分表の値ではない。
const SERVINGS = require('./servings.json');

// 成分表の値の記号を数値に直す。
//   "12.3"  → 12.3        "(12.3)" → 12.3(推定値。成分表では括弧で表す)
//   "Tr"    → 0(微量)     "-" / "*" / 空 → null(未測定・該当なし)
function parseValue(raw) {
  if (raw === undefined || raw === null) return null;
  let s = String(raw).trim();
  if (s === '' || s === '-' || s === '*') return null;
  if (s === 'Tr' || s === '(Tr)') return 0;
  s = s.replace(/^\(|\)$/g, '');
  const n = Number(s);
  if (!Number.isFinite(n)) return null;
  // xlsx内の浮動小数点の誤差(64.900000000000006など)を丸める
  return Math.round(n * 10000) / 10000;
}

// 食品名を検索・表示しやすく整える。
//   "＜鳥肉類＞　にわとり　［若どり・主品目］　むね　皮なし　生"
//   → "にわとり 若どり むね 皮なし 生"
function cleanName(raw) {
  return String(raw)
    .replace(/＜[^＞]*＞/g, ' ') // 食品の大分類
    // 先頭の小分類(まぐろ類など)は食品の特定に必要なので、括弧だけ外して残す。
    // 大分類(＜…＞)を消した後の先頭にある場合だけが対象で、末尾の補足書き(…を含むもの)は残す。
    .replace(/^[\s　]*（([^）]*)）/, ' $1 ')
    .replace(/［([^］]*)］/g, (_, inner) => ' ' + inner.replace(/・?(主品目|副品目)/g, '') + ' ')
    .replace(/[\s　]+/g, ' ')
    .trim();
}

// 備考欄の「別名： オート、オーツ」を配列にする。
function parseAliases(note) {
  if (!note) return [];
  const out = [];
  for (const line of String(note).split(/\r?\n/)) {
    const m = /^別名[:：]\s*(.+)$/.exec(line.trim());
    if (m) out.push(...m[1].split(/[、,，]/).map((x) => x.trim()).filter(Boolean));
  }
  return out;
}

const shared = readShared(srcDir);
const rows = readSheet(srcDir, 'sheet1.xml', shared).filter((r) => r.r >= 13 && r.cells[1]);

const foods = [];
const missing = Object.fromEntries(NUTRIENTS.map((n) => [n.key, 0]));
let skippedNoKcal = 0;

for (const r of rows) {
  const c = r.cells;
  const values = NUTRIENTS.map((n) => {
    for (const col of n.cols) {
      const v = parseValue(c[col]);
      if (v !== null) return v;
    }
    return null;
  });
  // エネルギーが無い食品は、食事の記録に使えないので除く。
  if (values[0] === null) {
    skippedNoKcal++;
    continue;
  }
  NUTRIENTS.forEach((n, i) => {
    if (values[i] === null) missing[n.key]++;
  });

  const code = String(c[1]);
  const food = {
    code,
    group: GROUPS[String(c[0])] || String(c[0]),
    name: cleanName(c[3]),
    values,
  };
  const aliases = parseAliases(c[61]);
  if (aliases.length) food.aliases = aliases;  const serving = SERVINGS[code];
  if (serving) {
    food.serving = { label: serving[0], g: serving[1] };
  }
  foods.push(food);
}

const output = {
  source: {
    name: '日本食品標準成分表(八訂)増補2023年',
    publisher: '文部科学省',
    url: 'https://www.mext.go.jp/a_menu/syokuhinseibun/mext_00001.html',
    file: '第2章(データ) 2026年3月27日付(正誤表反映版)',
    note: '可食部100gあたりの成分値。アプリで使う栄養素のみを抜き出し、食品名を整形している(加工して作成)。',
  },
  nutrients: NUTRIENTS.map(({ key, name, unit }) => ({ key, name, unit })),
  foods,
};

fs.mkdirSync(path.dirname(outFile), { recursive: true });
fs.writeFileSync(outFile, JSON.stringify(output));

const bytes = fs.statSync(outFile).size;
console.log(`食品: ${foods.length}件(エネルギー欠損で除外: ${skippedNoKcal}件)`);
console.log(`出力: ${outFile} (${(bytes / 1024).toFixed(0)}KB)`);
console.log('栄養素ごとの欠損(未測定)件数:');
for (const n of NUTRIENTS) console.log(`  ${n.key.padEnd(5)} ${String(missing[n.key]).padStart(5)} 件`);
const withServing = foods.filter((f) => f.serving).length;
console.log(`「1食分」の目安つき: ${withServing}件 / 別名つき: ${foods.filter((f) => f.aliases).length}件`);
