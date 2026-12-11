import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_app/data/database.dart';
import 'package:receipt_app/receipt/categorizer.dart';
import 'package:receipt_app/receipt/date_normalizer.dart';

void main() {
  final now = DateTime(2026, 11, 1);

  group('normalizeReceiptDate', () {
    test('formati giorno/mese/anno', () {
      expect(normalizeReceiptDate('15/01/2019', now: now), DateTime(2019, 1, 15));
      expect(normalizeReceiptDate('25.12.2023', now: now), DateTime(2023, 12, 25));
      expect(normalizeReceiptDate('03-04-24', now: now), DateTime(2024, 4, 3));
      expect(normalizeReceiptDate('2024-11-15', now: now), DateTime(2024, 11, 15));
    });
    test('mese/giorno solo se obbligato', () {
      expect(normalizeReceiptDate('05/26/2016', now: now), DateTime(2016, 5, 26));
      expect(normalizeReceiptDate('05/06/2016', now: now), DateTime(2016, 6, 5));
    });
    test('mesi in lettere', () {
      expect(normalizeReceiptDate('15 Jan 2019', now: now), DateTime(2019, 1, 15));
      expect(normalizeReceiptDate('Mar 3, 2018', now: now), DateTime(2018, 3, 3));
      expect(normalizeReceiptDate('7 ott 2025', now: now), DateTime(2025, 10, 7));
    });
    test('date impossibili o future', () {
      expect(normalizeReceiptDate('31/02/2024', now: now), isNull);
      expect(normalizeReceiptDate('01/01/2030', now: now), isNull);
      expect(normalizeReceiptDate('', now: now), isNull);
    });
  });

  group('esercente', () {
    test('merchantKey toglie forma societaria e numeri', () {
      expect(merchantKey('CONAD SUPERSTORE S.R.L. 0123'), 'CONAD SUPERSTORE');
      expect(merchantKey('OJC MARKETING SDN BHD'), 'OJC MARKETING');
      expect(merchantKey('Caffè Rossi & Figli'), 'CAFFE ROSSI AND FIGLI');
    });
    test('merchantKey: "unipersonale" e forme societarie attaccate', () {
      for (final name in [
        'The Bakery S.r.l.unipersonale',
        'The Bakery S.R.L. Unipersonale',
        'The Bakery S.r.l,unipersonale',
        'The Bakery S.R.L. unipersonale',
      ]) {
        expect(merchantKey(name), 'THE BAKERY', reason: name);
      }
      expect(merchantKey('Cds S.pa'), 'CDS');
      expect(merchantKey('Coco Bar'), 'COCO BAR');
      expect(merchantKey('Spass Pub'), 'SPASS PUB');
    });
    test('resolveMerchant propone il nome che hai già usato', () {
      const recent = ['The Bakery', 'Famila', 'Conad'];
      const aliases = {'CDS': 'Famila'};
      expect(resolveMerchant('THE BAKERY S.R.L. UNIPERSONALE', aliases: aliases, recent: recent), 'The Bakery');
      expect(resolveMerchant('Cds S.p.A.', aliases: aliases, recent: recent), 'Famila');
      expect(resolveMerchant('Bar Nuovo', aliases: aliases, recent: recent), 'Bar Nuovo');
      expect(resolveMerchant('', aliases: aliases, recent: recent), '');
    });
    test('distinctMerchants tiene il nome più recente di ogni esercente', () {
      expect(distinctMerchants(['The Bakery', 'The Bakery S.r.l.', 'Conad', 'CONAD', 'Coop']), ['The Bakery', 'Conad', 'Coop']);
    });
    test('displayMerchant', () {
      expect(displayMerchant('*** SUPERMERCATO MILANO ***'), 'Supermercato Milano');
      expect(displayMerchant('UNKNOWN'), '');
      expect(displayMerchant('ESSELUNGA S.P.A.'), 'Esselunga S.P.A.');
    });
  });

  group('suggestCategory', () {
    final cats = [
      for (var i = 0; i < defaultCategories.length; i++) CategoryKeywords.parse(i + 1, defaultCategories[i].keywords),
    ];
    int idOf(String name) => defaultCategories.indexWhere((c) => c.name == name) + 1;

    test('regola imparata esatta e con errori di OCR', () {
      final rules = {'BAR DA MARIO': idOf('Svago')};
      expect(suggestCategory(merchant: 'Bar da Mario', rules: rules, categories: cats).categoryId, idOf('Svago'));
      final fuzzy = suggestCategory(merchant: 'BAR DA MAR1O', rules: rules, categories: cats);
      expect(fuzzy.categoryId, idOf('Svago'));
      expect(fuzzy.source, SuggestionSource.learned);
    });

    test('parole chiave nel nome', () {
      expect(suggestCategory(merchant: 'FARMACIA CENTRALE', rules: {}, categories: cats).categoryId, idOf('Salute'));
      expect(suggestCategory(merchant: 'Esselunga Spa', rules: {}, categories: cats).categoryId, idOf('Spesa'));
      expect(suggestCategory(merchant: "McDonald's Petronas", rules: {}, categories: cats).categoryId,
          idOf('Ristoranti e bar'));
    });

    test('parole chiave nel corpo se il nome non basta', () {
      final s = suggestCategory(
          merchant: 'Rossi Srl', ocrText: 'ROSSI SRL\nGASOLIO 40,00\nTOTALE 40,00', rules: {}, categories: cats);
      expect(s.categoryId, idOf('Trasporti'));
    });

    test('a parità di punti vince la parola più lunga', () {
      expect(suggestCategory(merchant: 'PlayStation Store', rules: {}, categories: cats).categoryId, idOf('Svago'));
      final t = suggestCategory(merchant: 'TicketOne', rules: {}, categories: cats);
      expect((t.categoryId, t.matched), (idOf('Svago'), 'TICKETONE'));
      // Stessa lunghezza: resta la prima in elenco.
      expect(suggestCategory(merchant: "McDonald's Petronas", rules: {}, categories: cats).categoryId,
          idOf('Ristoranti e bar'));
    });

    test('parole aggiunte nella 0.5', () {
      for (final (merchant, category) in [
        ('Officina Meccanica Rossi', 'Trasporti'),
        ('Gommista Etna', 'Trasporti'),
        ('Enilive Station', 'Trasporti'),
        ('Studio Dentistico Bianchi', 'Salute'),
        ('Plenitude', 'Casa e bollette'),
        ('OVS', 'Shopping'),
        ('Mercato Coperto', 'Spesa'),
        ('Barbiere Toni', 'Altro'),
        ('Poste Italiane', 'Altro'),
      ]) {
        expect(suggestCategory(merchant: merchant, rules: {}, categories: cats).categoryId, idOf(category),
            reason: merchant);
      }
    });

    test('nessun indizio', () {
      expect(suggestCategory(merchant: 'XYZ', rules: {}, categories: cats).source, SuggestionSource.none);
    });
  });
}
