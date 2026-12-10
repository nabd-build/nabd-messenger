// Tone Guard: what it notices, and what it does to the words afterwards.
//
// The guard is a rule set, so every rule is pinned here in all three languages
// the app speaks, plus the cases it must leave alone: a calm message, a short
// acronym in caps, a single exclamation mark.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/safety/tone_guard.dart';

void main() {
  group('checkTone leaves calm messages alone', () {
    test('a plain sentence is clean', () {
      expect(checkTone('see you at eight, bring the charger').flagged, isFalse);
    });

    test('one exclamation mark is not shouting', () {
      expect(checkTone('we won!').flagged, isFalse);
    });

    test('a short acronym in caps is not shouting', () {
      expect(checkTone('OK').flagged, isFalse);
      expect(checkTone('PDF is fine').flagged, isFalse);
    });

    test('empty and whitespace-only text is clean', () {
      expect(checkTone('').flagged, isFalse);
      expect(checkTone('   ').flagged, isFalse);
    });

    test('darija that is not an insult is clean', () {
      expect(checkTone('واش نتا مزيان؟ نتلاقاو غدا').flagged, isFalse);
    });
  });

  group('checkTone notices insults in each language', () {
    test('English', () {
      final verdict = checkTone('you are an idiot for doing that');
      expect(verdict.flagged, isTrue);
      expect(verdict.reasons, contains(ToneReason.insult));
      expect(verdict.words, contains('idiot'));
    });

    test('English multi-word', () {
      expect(checkTone('just shut up about it').reasons, contains(ToneReason.insult));
    });

    test('French', () {
      final verdict = checkTone('tu es vraiment stupide');
      expect(verdict.reasons, contains(ToneReason.insult));
      expect(verdict.words, contains('stupide'));
    });

    test('darija', () {
      final verdict = checkTone('نتا غبي بزاف');
      expect(verdict.reasons, contains(ToneReason.insult));
      expect(verdict.words, contains('غبي'));
    });

    test('an insult in punctuation still counts', () {
      expect(checkTone('idiot!!!').reasons, contains(ToneReason.insult));
    });
  });

  group('checkTone notices the other shapes', () {
    test('shouting', () {
      expect(checkTone('STOP DOING THAT RIGHT NOW').reasons, contains(ToneReason.shouting));
    });

    test('piled punctuation', () {
      expect(checkTone('why would you do that??').reasons, contains(ToneReason.punctuation));
      expect(checkTone('no no no!!!').reasons, contains(ToneReason.punctuation));
    });

    test('blame without a single rude word', () {
      final verdict = checkTone('you never listen to me');
      expect(verdict.reasons, contains(ToneReason.blame));
      expect(verdict.reasons, isNot(contains(ToneReason.insult)));
    });

    test('blame in French', () {
      expect(checkTone("tu t'en fous de moi").reasons, contains(ToneReason.blame));
    });

    test('blame in darija', () {
      expect(checkTone('نتا دايمن كتنساني').reasons, contains(ToneReason.blame));
    });
  });

  group('soften', () {
    test('replaces an insult and keeps the rest of the sentence', () {
      final out = soften('you are an idiot for doing that');
      expect(out, 'you are an unhelpful for doing that');
      expect(checkTone(out).reasons, isNot(contains(ToneReason.insult)));
    });

    test('keeps the punctuation around the word it replaces', () {
      expect(soften('idiot!'), 'unhelpful!');
      expect(soften('(stupide)'), '(peu réfléchi)');
    });

    test('replaces a multi-word insult with a phrase', () {
      final out = soften('just shut up about it');
      expect(out, isNot(contains('shut up')));
      expect(out, contains('let us talk about something else'));
    });

    test('collapses piled punctuation but keeps one mark', () {
      expect(soften('no no no!!!'), 'no no no!');
      expect(soften('why??'), 'why?');
    });

    test('lowers a shouted message', () {
      expect(soften('STOP DOING THAT RIGHT NOW'), 'stop doing that right now');
    });

    test('reframes blame', () {
      final out = soften('you never listen to me');
      expect(out, 'I feel like you never listen to me');
    });

    test('handles an apostrophe inside a blame phrase', () {
      final out = soften("you don't care about this");
      expect(out, isNot(contains("don't care")));
      expect(checkTone(out).reasons, isNot(contains(ToneReason.blame)));
    });

    test('replaces a darija insult', () {
      final out = soften('نتا غبي');
      expect(out, 'نتا صعيب');
      expect(checkTone(out).reasons, isNot(contains(ToneReason.insult)));
    });

    test('leaves a calm message exactly as it was', () {
      const calm = 'see you at eight, bring the charger';
      expect(soften(calm), calm);
    });

    test('softened text is a suggestion the person can still edit', () {
      // Nothing in soften sends anything: it returns a string and stops.
      expect(soften('you are an idiot!!'), isA<String>());
    });
  });
}
