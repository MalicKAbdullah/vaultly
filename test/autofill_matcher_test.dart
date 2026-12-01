import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/core/interfaces/autofill_bridge.dart';
import 'package:vaultkey/src/features/autofill/services/autofill_matcher.dart';

import 'fakes/fakes.dart';

void main() {
  group('AutofillMatcher.score', () {
    test('exact host match scores highest', () {
      final entry = makeEntry(url: 'https://github.com/login');
      expect(
        AutofillMatcher.score(
          entry,
          const AutofillFillRequest(domain: 'github.com'),
        ),
        100,
      );
    });

    test('www. and scheme differences do not matter', () {
      final entry = makeEntry(url: 'www.github.com');
      expect(
        AutofillMatcher.score(
          entry,
          const AutofillFillRequest(domain: 'github.com'),
        ),
        100,
      );
    });

    test('subdomain of the entry host is a suffix match', () {
      final entry = makeEntry(url: 'google.com');
      expect(
        AutofillMatcher.score(
          entry,
          const AutofillFillRequest(domain: 'accounts.google.com'),
        ),
        80,
      );
    });

    test('entry stored with a subdomain still matches the bare domain', () {
      final entry = makeEntry(url: 'accounts.google.com');
      expect(
        AutofillMatcher.score(
          entry,
          const AutofillFillRequest(domain: 'google.com'),
        ),
        80,
      );
    });

    test(
        'an unrelated host that merely ends with the same letters does '
        'not match', () {
      final entry = makeEntry(url: 'notgithub.com');
      expect(
        AutofillMatcher.score(
          entry,
          const AutofillFillRequest(domain: 'github.com'),
        ),
        0,
      );
    });

    test('a title naming a label of the page host matches below the host', () {
      const request = AutofillFillRequest(domain: 'accounts.google.com');
      expect(
        AutofillMatcher.score(makeEntry(title: 'Google', url: ''), request),
        AutofillMatcher.titleLabel,
      );
      // Whole words only, and never the top-level domain.
      expect(
        AutofillMatcher.score(makeEntry(title: 'Googlers', url: ''), request),
        0,
      );
      expect(
        AutofillMatcher.score(
          makeEntry(title: 'shop.com', url: ''),
          const AutofillFillRequest(domain: 'bank.com'),
        ),
        0,
      );
    });

    test('an app matches its own entry, then the site its package declares',
        () {
      const request = AutofillFillRequest(package: 'com.github.android');
      expect(
        AutofillMatcher.score(
          makeEntry(url: 'androidapp://com.github.android'),
          request,
        ),
        AutofillMatcher.sameApp,
      );
      expect(
        AutofillMatcher.score(makeEntry(url: 'github.com'), request),
        AutofillMatcher.packageDomain,
      );
      expect(
        AutofillMatcher.score(
          makeEntry(url: 'bank.co.uk'),
          const AutofillFillRequest(package: 'uk.co.bank.app'),
        ),
        AutofillMatcher.packageDomain,
      );
      expect(
        AutofillMatcher.score(
          makeEntry(url: 'github.com'),
          const AutofillFillRequest(package: 'org.unrelated.app'),
        ),
        0,
      );
    });

    test('a package matches only the domain it declares', () {
      const request = AutofillFillRequest(package: 'com.android.settings');
      expect(
        AutofillMatcher.score(
          makeEntry(title: 'Company intranet', url: 'com.example'),
          request,
        ),
        0,
      );
    });

    test('no domain and no package means no match', () {
      expect(
        AutofillMatcher.score(makeEntry(), const AutofillFillRequest()),
        0,
      );
    });
  });

  group('AutofillMatcher.score — trusted-browser web forms', () {
    // A page in a trusted browser arrives as its host alone; the browser's
    // package is never part of the request.
    test('a web request matches on the host', () {
      const request = AutofillFillRequest(domain: 'github.com');
      expect(
        AutofillMatcher.score(makeEntry(url: 'github.com'), request),
        100,
      );
    });

    test('a subdomain web form still ranks against the base entry', () {
      const request = AutofillFillRequest(domain: 'accounts.google.com');
      expect(
        AutofillMatcher.score(makeEntry(url: 'google.com'), request),
        80,
      );
    });

    test('rank picks the host-matching entry for a web request', () {
      final gh = makeEntry(id: 'gh', title: 'GitHub', url: 'github.com');
      final bank = makeEntry(id: 'bank', title: 'Bank', url: 'bank.example');
      final ranked = AutofillMatcher.rank(
        [bank, gh],
        const AutofillFillRequest(domain: 'github.com'),
      );
      expect(ranked.map((e) => e.id), ['gh']);
    });
  });

  group('AutofillMatcher.rank', () {
    test('orders by score and drops non-matches', () {
      final exact = makeEntry(id: '1', title: 'GitHub', url: 'github.com');
      final titleOnly =
          makeEntry(id: '2', title: 'GitHub backup codes', url: '');
      final unrelated = makeEntry(id: '3', title: 'Bank', url: 'bank.example');
      final ranked = AutofillMatcher.rank(
        [unrelated, titleOnly, exact],
        const AutofillFillRequest(domain: 'github.com'),
      );
      expect(ranked.map((e) => e.id), ['1', '2']);
    });

    test('ties are broken alphabetically by title', () {
      final b = makeEntry(id: 'b', title: 'Beta', url: 'site.example');
      final a = makeEntry(id: 'a', title: 'Alpha', url: 'site.example');
      final ranked = AutofillMatcher.rank(
        [b, a],
        const AutofillFillRequest(domain: 'site.example'),
      );
      expect(ranked.map((e) => e.id), ['a', 'b']);
    });

    test('returns empty when nothing matches (caller falls back to all)', () {
      final ranked = AutofillMatcher.rank(
        [makeEntry(url: 'bank.example')],
        const AutofillFillRequest(domain: 'github.com'),
      );
      expect(ranked, isEmpty);
    });
  });
}
