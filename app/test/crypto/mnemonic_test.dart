import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/mnemonic.dart';

// Vectors from the BIP-39 reference test set
// (https://github.com/trezor/python-mnemonic/blob/master/vectors.json), 128-bit
// entropy vectors only: that is the phrase length Nabd uses.
void main() {
  const vectors = <List<String>>[
    <String>[
      '00000000000000000000000000000000',
      'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about',
    ],
    <String>[
      '7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f7f',
      'legal winner thank year wave sausage worth useful legal winner thank yellow',
    ],
    <String>[
      '80808080808080808080808080808080',
      'letter advice cage absurd amount doctor acoustic avoid letter advice cage above',
    ],
    <String>[
      'ffffffffffffffffffffffffffffffff',
      'zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo wrong',
    ],
    <String>[
      '9e885d952ad362caeb4efe34a8e91bd2',
      'ozone drill grab fiber curtain grace pudding thank cruise elder eight picnic',
    ],
    <String>[
      'c0ba5a8e914111210f2bd131f3d5e08d',
      'scheme spot photo card baby mountain device kick cradle pact join borrow',
    ],
  ];

  test('entropy encodes to the published phrase', () {
    for (final v in vectors) {
      final words = entropyToMnemonic(unhex(v[0]));
      expect(words.join(' '), v[1]);
    }
  });

  test('phrase decodes back to the same entropy', () {
    for (final v in vectors) {
      final entropy = mnemonicToEntropy(splitMnemonicInput(v[1]));
      expect(hex(entropy), v[0]);
    }
  });

  test('a wrong checksum is rejected', () {
    const bad = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon';
    expect(() => mnemonicToEntropy(splitMnemonicInput(bad)), throwsA(isA<InvalidMnemonicException>()));
  });

  test('an unknown word is rejected', () {
    const bad = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon zzzzzz';
    expect(() => mnemonicToEntropy(splitMnemonicInput(bad)), throwsA(isA<InvalidMnemonicException>()));
  });

  test('a phrase of the wrong length is rejected', () {
    expect(() => mnemonicToEntropy(const <String>['abandon', 'ability']), throwsA(isA<InvalidMnemonicException>()));
  });
}
