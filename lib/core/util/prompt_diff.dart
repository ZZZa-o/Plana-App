/// 把提示词拆成 tag 或句子，并计算两份内容之间的增删。
/// 纯 tag 串按逗号切分；混合自然语言的提示词会把完整句子作为一个比对单元，避免句内
/// 逗号造成虚假的多项增删。
library;

/// 提示词里的一个比对单元：一枚 tag 或一句话。
class PromptUnit {
  const PromptUnit(this.text, this.start);

  /// 原文里的这一段，去掉首尾空白；tag 还去掉句末标点。
  final String text;

  /// [text] 在原文里的起点。
  final int start;

  int get end => start + text.length;

  /// 比对用的键。空白折叠、句末标点去掉；三个词以上的文本不分大小写。
  /// 短 tag 原样比，下划线也不归一：`cat girl` 与 `cat_girl` 是两个不同的 tag。
  String get key {
    final t = text.replaceAll(_spaces, ' ').replaceFirst(_trailingStops, '');
    return _words(t) >= 3 ? t.toLowerCase() : t;
  }
}

final _spaces = RegExp(r'\s+');
final _trailingStops = RegExp(r'[.!?。！？]+$');
final _capital = RegExp(r'^[A-Z]');

bool _isSpace(String c) => c == ' ' || c == '\t' || c == '\n' || c == '\r';

bool _isComma(String c) => c == ',' || c == '，';

bool _isStop(String c) => '.!?。！？'.contains(c);

int _words(String s) {
  final t = s.trim();
  return t.isEmpty ? 0 : t.split(_spaces).length;
}

/// [i] 处是不是一句的末尾。`.` `!` `?` 后面得跟空白或到头，避免把数里的点或 tag 中间
/// 的标点认成句末；全角的 `。！？` 本身就是句末。
bool _endsSentence(String s, int i) {
  final c = s[i];
  if (c == '。' || c == '！' || c == '？') return true;
  if (c != '.' && c != '!' && c != '?') return false;
  return i + 1 == s.length || _isSpace(s[i + 1]);
}

/// 把一条提示词切成比对单元，按原文顺序。
///
/// 先按句末标点和换行切成一句一句，每句再按逗号切分。没有句末标点时，每一截都是一个
/// 单元；有句末标点时，会把句子部分合并，前置的 tag 仍各自保留。
List<PromptUnit> promptUnits(String s) {
  var prosey = false;
  for (var i = 0; i < s.length && !prosey; i++) {
    prosey = _endsSentence(s, i);
  }
  final out = <PromptUnit>[];
  var from = 0;
  for (var i = 0; i < s.length; i++) {
    if (s[i] == '\n') {
      _cut(s, from, i, prosey: prosey, stopped: false, out: out);
      from = i + 1;
    } else if (_endsSentence(s, i)) {
      _cut(s, from, i + 1, prosey: prosey, stopped: true, out: out);
      from = i + 1;
    }
  }
  _cut(s, from, s.length, prosey: prosey, stopped: false, out: out);
  return out;
}

/// 一句 [a, b) 切成单元追加进 [out]。[stopped] 表示这句收在句末标点上。
void _cut(
  String s,
  int a,
  int b, {
  required bool prosey,
  required bool stopped,
  required List<PromptUnit> out,
}) {
  final pieces = <(int, int)>[];
  var p = a;
  for (var i = a; i <= b; i++) {
    if (i < b && !_isComma(s[i])) continue;
    var x = p, y = i;
    while (x < y && _isSpace(s[x])) {
      x++;
    }
    while (y > x && _isSpace(s[y - 1])) {
      y--;
    }
    if (y > x) pieces.add((x, y));
    p = i + 1;
  }
  if (pieces.isEmpty) return;
  final texts = [for (final (x, y) in pieces) s.substring(x, y)];

  // 句子从第几截开始；等于截数 = 这句里没有句子，全是 tag。
  var head = pieces.length;
  if (prosey) {
    var k = texts.indexWhere(_capital.hasMatch);
    if (k < 0) {
      // 没有大写开头的：从句末往回数，连续的长文本才算句子，避免吞掉中间的 tag。
      k = pieces.length;
      while (k > 0 && _words(texts[k - 1]) >= 3) {
        k--;
      }
      if (k == pieces.length) k = -1;
    }
    if (k >= 0 && _words(s.substring(pieces[k].$1, b)) >= 3) head = k;
  }

  for (var k = 0; k < head; k++) {
    final (x, y) = pieces[k];
    var e = y;
    // 句末标点落在最后一截 tag 上时只是分隔；整截就是标点时原样保留。
    if (stopped && k == pieces.length - 1) {
      while (e > x && _isStop(s[e - 1])) {
        e--;
      }
      while (e > x && _isSpace(s[e - 1])) {
        e--;
      }
      if (e == x) e = y;
    }
    out.add(PromptUnit(s.substring(x, e), x));
  }
  if (head < pieces.length) {
    final x = pieces[head].$1;
    out.add(PromptUnit(s.substring(x, pieces.last.$2), x));
  }
}

/// 两份提示词之间的增删。
class PromptDiff {
  const PromptDiff({required this.added, required this.removed});

  /// 新内容里的单元，按新内容中的顺序。
  final List<PromptUnit> added;

  /// 旧内容里已不存在的单元，按旧内容中的顺序。
  final List<PromptUnit> removed;

  bool get isEmpty => added.isEmpty && removed.isEmpty;
}

/// [after] 相对 [before] 的增删。按 [PromptUnit.key] 比较，不看顺序：重排不算内容改动。
PromptDiff diffPrompt(String before, String after) {
  final a = promptUnits(before), b = promptUnits(after);
  final had = {for (final u in a) u.key};
  final has = {for (final u in b) u.key};
  return PromptDiff(
    added: [
      for (final u in b)
        if (!had.contains(u.key)) u,
    ],
    removed: [
      for (final u in a)
        if (!has.contains(u.key)) u,
    ],
  );
}
