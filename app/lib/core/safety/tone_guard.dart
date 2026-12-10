// Tone Guard: the check that runs on the phone before a message leaves it.
//
// This is a rule set, not a model, and the app says so in the settings row: a
// short insult list in the three languages the app speaks, shouting, piled-up
// punctuation and a few blame phrases. That is enough to catch the message
// someone writes in the first angry minute, which is the message this feature
// exists for. Nothing here touches the network, and nothing is stored.
//
// The lists are deliberately short. A long one would pretend to understand
// language; this one only claims to notice a handful of things a person would
// also notice.
/// Why a message was flagged.
enum ToneReason { insult, blame, shouting, punctuation }

/// What the guard noticed, and which words it noticed.
class ToneVerdict {
  const ToneVerdict({this.reasons = const <ToneReason>{}, this.words = const <String>[]});

  final Set<ToneReason> reasons;
  final List<String> words;

  /// Nothing to say about this message.
  static const ToneVerdict clean = ToneVerdict();

  /// True when the guard has something to offer before sending.
  bool get flagged => reasons.isNotEmpty;
}

/// Reads [text] the way the guard does.
ToneVerdict checkTone(String text) {
  final normalized = _normalize(text);
  if (normalized.isEmpty) return ToneVerdict.clean;
  final padded = ' $normalized ';
  final reasons = <ToneReason>{};
  final words = <String>[];

  for (final word in _insults.keys) {
    if (padded.contains(' $word ')) {
      reasons.add(ToneReason.insult);
      words.add(word);
    }
  }
  for (final phrase in _phraseInsults.keys) {
    if (padded.contains(' $phrase ')) {
      reasons.add(ToneReason.insult);
      words.add(phrase);
    }
  }
  for (final phrase in _blame.keys) {
    if (padded.contains(' $phrase ')) {
      reasons.add(ToneReason.blame);
      words.add(phrase);
    }
  }
  if (_shouting(text)) reasons.add(ToneReason.shouting);
  if (RegExp(r'[!?]{2,}').hasMatch(text)) reasons.add(ToneReason.punctuation);

  return ToneVerdict(reasons: reasons, words: words);
}

/// A calmer version of [text]: insults replaced, blame reframed, shouting
/// lowered and piled punctuation collapsed.
///
/// This is a mechanical rewrite and it shows. It is offered as text in the
/// message box so the person can read it and change it, never sent on its own.
String soften(String text) {
  var out = text;

  // Phrases first, longest first, so "shut up" is gone before single words run.
  final phrases = <String>[..._phraseInsults.keys, ..._blame.keys]
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final phrase in phrases) {
    final replacement = _phraseInsults[phrase] ?? _blame[phrase]!;
    out = out.replaceAll(_phrasePattern(phrase), replacement);
  }

  out = out.splitMapJoin(RegExp(r'\S+'), onMatch: (match) {
    final token = match[0]!;
    final lead = RegExp(r'^[^\p{L}\p{N}]*', unicode: true).stringMatch(token) ?? '';
    final trail = RegExp(r'[^\p{L}\p{N}]*$', unicode: true).stringMatch(token) ?? '';
    if (lead.length + trail.length >= token.length) return token;
    final core = token.substring(lead.length, token.length - trail.length);
    final replacement = _insults[core.toLowerCase()];
    if (replacement == null) return token;
    return '$lead$replacement$trail';
  });

  out = out.replaceAllMapped(RegExp(r'([!?])\1+'), (m) => m[1]!);
  if (_shouting(out)) out = out.toLowerCase();
  return out.trim();
}

/// Lowercase, with apostrophes dropped and every run of other punctuation and
/// symbols turned into one space. Dropping apostrophes is what lets "you don't
/// care" compare equal to the stored "you dont care".
String _normalize(String text) => text
    .toLowerCase()
    .replaceAll(RegExp("[\u2018\u2019']"), '')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// One phrase as a case-insensitive pattern that tolerates any punctuation or
/// spacing between its words, and an apostrophe anywhere inside a word, so
/// "you dont care" also finds "you don't care" and "ferme la" finds
/// "ferme-la".
RegExp _phrasePattern(String phrase) => RegExp(
      phrase.split(' ').map((word) => word.split('').map(RegExp.escape).join("['\u2019]?")).join(r'[^\p{L}\p{N}]+'),
      caseSensitive: false,
      unicode: true,
    );

/// Mostly capital Latin letters, and long enough for the caps to be a choice.
bool _shouting(String text) {
  var upper = 0;
  var letters = 0;
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    if (!RegExp(r'[A-Za-z]').hasMatch(ch)) continue;
    letters++;
    if (ch == ch.toUpperCase()) upper++;
  }
  return letters >= 12 && upper / letters >= 0.7;
}

/// Single words, with the milder word each one becomes. Keys are lowercase and
/// free of punctuation, which is what [checkTone] compares against.
const Map<String, String> _insults = <String, String>{
  // English
  'idiot': 'unhelpful',
  'idiots': 'unhelpful',
  'stupid': 'unhelpful',
  'dumb': 'unhelpful',
  'moron': 'unhelpful',
  'loser': 'unhelpful',
  'pathetic': 'upsetting',
  'useless': 'unhelpful',
  'jerk': 'unhelpful',
  'asshole': 'unhelpful',
  'bastard': 'unhelpful',
  'fool': 'unhelpful',
  // French
  'idiote': 'agaçant',
  'imbécile': 'agaçant',
  'imbecile': 'agaçant',
  'stupide': 'peu réfléchi',
  'connard': 'agaçant',
  'connasse': 'agaçante',
  'salaud': 'décevant',
  'débile': 'agaçant',
  'debile': 'agaçant',
  'nul': 'décevant',
  'nulle': 'décevante',
  // Arabic and darija
  'غبي': 'صعيب',
  'غبية': 'صعيبة',
  'حمار': 'عنيد',
  'حمارة': 'عنيدة',
  'حقير': 'قاسح',
  'كلب': 'قاسح',
  'مسخوط': 'قاسح',
  'بركاج': 'مقلق',
  'خرا': 'مشكل',
  'اخرس': 'سكت شوية',
  'أحمق': 'صعيب',
  'احمق': 'صعيب',
  'تافه': 'صعيب',
  'سخيف': 'صعيب',
};

/// Insults that are more than one word.
const Map<String, String> _phraseInsults = <String, String>{
  'shut up': 'let us talk about something else',
  'hate you': 'I am upset with you',
  'ta gueule': "parlons d'autre chose",
  'ferme la': "parlons d'autre chose",
  'سير تقود': 'خد شوية ديال الوقت',
};

/// The "you always / you never" shape, which reads as an accusation even when
/// every word in it is polite.
const Map<String, String> _blame = <String, String>{
  'you always': 'I feel like you often',
  'you never': 'I feel like you never',
  'you dont care': 'I feel like this matters to you less than it does to me',
  'tu ten fous': "j'ai l'impression que ça ne te touche pas",
  'tu ne penses jamais': "j'ai l'impression que tu ne penses pas souvent",
  'نتا دايمن': 'كنحس بلي نتا غالبا',
  'عمرك ما': 'واقيلا عمرك ما',
};
