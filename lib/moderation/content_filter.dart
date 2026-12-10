/// A simple filter for what members post where others can see it (video comments, prayer
/// requests on the wall). App Review 1.2 asks for a way to filter objectionable material;
/// reports, blocking and the admins' review do the rest.
///
/// It matches whole words, ignoring case and common letter swaps (0→o, 1→i, 3→e, 4→a, 5→s, @→a,
/// $→s), so "Scunthorpe"-style false alarms don't happen inside normal words.
library;

const _blocked = <String>{
  'fuck', 'fucking', 'fucker', 'fucked', 'motherfucker', 'shit', 'shitty', 'bullshit', 'bitch', 'bitches',
  'bastard', 'asshole', 'dick', 'dickhead', 'cock', 'cunt', 'pussy', 'whore', 'slut', 'porn', 'porno',
  'nude', 'nudes', 'sex', 'sexy', 'rape', 'rapist', 'nigger', 'nigga', 'faggot', 'fag', 'retard', 'retarded',
  'kill yourself', 'kys', 'wtf', 'stfu',
};

String _normalize(String s) => s
    .toLowerCase()
    .replaceAll('0', 'o')
    .replaceAll('1', 'i')
    .replaceAll('3', 'e')
    .replaceAll('4', 'a')
    .replaceAll('5', 's')
    .replaceAll('@', 'a')
    .replaceAll(r'$', 's')
    .replaceAll(RegExp(r'[^a-z\s]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// True when [text] has a word or phrase we don't allow.
bool hasBlockedWords(String text) {
  final t = ' ${_normalize(text)} ';
  for (final w in _blocked) {
    if (t.contains(' $w ')) return true;
  }
  return false;
}

/// What to tell the member when [hasBlockedWords] stops a post.
const blockedWordsMessage = 'Please keep it kind. Your message has words we don’t allow in the app.';
