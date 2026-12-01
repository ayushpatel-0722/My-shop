import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/core/domain/fcm_tokens.dart';

void main() {
  test('a new token is added as the newest', () {
    expect(FcmTokens.merge(['a', 'b'], 'c'), ['a', 'b', 'c']);
  });

  test('only the latest 3 are kept', () {
    expect(FcmTokens.merge(['a', 'b', 'c'], 'd'), ['b', 'c', 'd']);
    expect(FcmTokens.merge(['a', 'b', 'c', 'd', 'e'], 'f'), ['d', 'e', 'f']);
  });

  test('no duplicates: a known token moves to the newest place', () {
    expect(FcmTokens.merge(['a', 'b', 'c'], 'a'), ['b', 'c', 'a']);
    expect(FcmTokens.merge(['a', 'b'], 'b'), ['a', 'b']);
  });

  test('empty tokens and junk are ignored', () {
    expect(FcmTokens.merge(['a', '', null, 5, ' '], 'b'), ['a', 'b']);
    expect(FcmTokens.merge(['a'], '  '), ['a']);
    expect(FcmTokens.merge(const [], 'a'), ['a']);
  });
}
