// 展開済みxlsx(XML)を読む最小のリーダー。依存パッケージなし。
const fs = require('fs');
const path = require('path');

function decode(s) {
  return s
    .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'").replace(/&#(\d+);/g, (_, n) => String.fromCharCode(+n))
    .replace(/&amp;/g, '&');
}

function readShared(dir) {
  const xml = fs.readFileSync(path.join(dir, 'xl', 'sharedStrings.xml'), 'utf8');
  const out = [];
  const re = /<si>([\s\S]*?)<\/si>/g;
  let m;
  while ((m = re.exec(xml))) {
    const parts = [...m[1].matchAll(/<t[^>]*>([\s\S]*?)<\/t>/g)].map((x) => decode(x[1]));
    out.push(parts.join(''));
  }
  return out;
}

function colToIndex(col) {
  let n = 0;
  for (const ch of col) n = n * 26 + (ch.charCodeAt(0) - 64);
  return n - 1;
}

// 戻り値: 行の配列。各行は { r: 行番号, cells: { 列インデックス: 値 } }
function readSheet(dir, file, shared) {
  const xml = fs.readFileSync(path.join(dir, 'xl', 'worksheets', file), 'utf8');
  const rows = [];
  const rowRe = /<row [^>]*?r="(\d+)"[^>]*?(?:\/>|>([\s\S]*?)<\/row>)/g;
  let rm;
  while ((rm = rowRe.exec(xml))) {
    const cells = {};
    const body = rm[2] || '';
    const cRe = /<c r="([A-Z]+)\d+"([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g;
    let cm;
    while ((cm = cRe.exec(body))) {
      const attrs = cm[2];
      const inner = cm[3] || '';
      const v = /<v>([\s\S]*?)<\/v>/.exec(inner);
      const isStr = /t="s"/.test(attrs);
      const inl = /<is>[\s\S]*?<t[^>]*>([\s\S]*?)<\/t>/.exec(inner);
      let val = null;
      if (isStr && v) val = shared[+v[1]];
      else if (inl) val = decode(inl[1]);
      else if (v) val = decode(v[1]);
      if (val !== null && val !== '') cells[colToIndex(cm[1])] = val;
    }
    rows.push({ r: +rm[1], cells });
  }
  return rows;
}

module.exports = { readShared, readSheet };
