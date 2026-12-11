#!/usr/bin/env python3
"""Un utente finto di Receipt, per fare analisi e grafici senza dati veri.

Scrive in <cartella> un CSV per ogni tabella del database dell'app, con gli
stessi nomi di colonna di lib/data/database.dart in snake_case: accounts,
categories, expenses, merchant_rules, limit_snapshots, plantings, settings.

Le abitudini sono inventate ma riconoscibili, così l'analisi ha qualcosa da
trovare: spesa grossa il sabato, caffè nei giorni feriali, bollette
bimestrali che seguono le stagioni, abbonamenti (con due aumenti di prezzo e
una palestra disdetta), assicurazione e bollo una volta l'anno, saldi, Natale,
vacanze d'agosto, sempre meno contanti, caffè registrati sempre meno.
Nell'agosto 2026 l'utente in vacanza non registra nulla per due settimane.

Come nell'app, la data di una spesa è alle 12:00 del giorno; created_at è
quando è stata registrata (subito, la domenica sera tutte insieme, o qualche
giorno dopo). Lo scontrino fotografato ha receipt_path e ocr_text.

L'isola (piante e copie dei limiti) è calcolata con le regole di
lib/island/rules.dart, portate qui sotto: l'utente aggiorna alla 0.4.0 l'8
novembre 2026.

    python3 tools/make_synthetic_user.py datasets/synthetic_user
"""
from __future__ import annotations

import csv
import datetime as dt
import json
import math
import re
import sys
import uuid
from pathlib import Path

import numpy as np

SEED = 20261110
FIRST_DAY = dt.date(2025, 1, 7)  # prima spesa registrata
LAST_DAY = dt.date(2026, 11, 9)  # ieri
NOW = dt.datetime(2026, 11, 10, 8, 30)
ISLAND_UPDATE = dt.datetime(2026, 11, 8, 18, 40)  # prima apertura della 0.4.0

CARD, CASH = 1, 2
SPESA, RISTO, TRASP, CASA, SALUTE, SHOP, SVAGO, ALTRO = range(1, 9)

# Come defaultCategories in lib/data/database.dart.
CATEGORIES = [
    (SPESA, 'Spesa', 'cart', 0xFF2E7D32,
     'supermercato,supermarket,market,alimentari,conad,coop,esselunga,lidl,eurospin,carrefour,despar,'
     'interspar,penny,aldi,md,todis,famila,pam,simply,tigre,crai,sigma,decò,iper,ipercoop,bennet,'
     'grocery,mart,minimarket,hypermarket,tesco,aeon,giant,mydin,lotus,99 speedmart,fresh,frutta,verdura,'
     'macelleria,panificio,forno,salumeria,pescheria'),
    (RISTO, 'Ristoranti e bar', 'restaurant', 0xFFE65100,
     'ristorante,trattoria,osteria,pizzeria,bar,caffè,caffe,cafe,café,pasticceria,gelateria,pub,birreria,'
     'paninoteca,rosticceria,kebab,sushi,mcdonald,burger king,kfc,starbucks,autogrill,restaurant,'
     'restoran,bistro,coffee,kopitiam,food,makan,mamak,bakery,tavola calda,coperto'),
    (TRASP, 'Trasporti', 'car', 0xFF1565C0,
     'carburante,benzina,gasolio,diesel,eni,agip,q8,esso,tamoil,shell,totalerg,erg,'
     'autostrada,autostrade,pedaggio,telepass,parcheggio,parking,trenitalia,italo,atac,gtt,'
     'taxi,uber,bus,metro,biglietto,fuel,petrol,petronas,caltex,toll,grab'),
    (CASA, 'Casa e bollette', 'home', 0xFF6A1B9A,
     'enel,hera,a2a,iren,acea,edison,gas,luce,acqua,bolletta,affitto,condominio,tim,vodafone,'
     'windtre,iliad,fastweb,internet,ikea,leroy merlin,brico,ferramenta,hardware,electric,utility'),
    (SALUTE, 'Salute', 'health', 0xFFC62828,
     'farmacia,parafarmacia,pharmacy,ospedale,medico,dentista,ottica,ottico,analisi,ticket,'
     'clinica,poliambulatorio,guardian,watsons,clinic'),
    (SHOP, 'Shopping', 'bag', 0xFFAD1457,
     'abbigliamento,scarpe,calzature,zara,h&m,decathlon,mediaworld,unieuro,euronics,amazon,'
     'libreria,feltrinelli,mondadori,profumeria,sephora,douglas,stationery,book,fashion,shoes,'
     'electronics,mall,store,boutique'),
    (SVAGO, 'Svago', 'movie', 0xFF00838F,
     'cinema,teatro,museo,concerto,palestra,gym,piscina,netflix,spotify,steam,playstation,'
     'giochi,lotto,tabacchi,viaggio,hotel,albergo,b&b,airbnb,booking'),
    (ALTRO, 'Altro', 'other', 0xFF546E7A, ''),
]

# Limiti mensili (euro), messi a inizio febbraio 2025 e mai cambiati.
LIMITS_EUR = {SPESA: 380, RISTO: 180, TRASP: 150, SVAGO: 130}

# Come l'OCR legge a volte il nome sullo scontrino (già passato da
# displayMerchant): forme societarie, numeri di negozio, lettere sbagliate.
OCR_VARIANTS = {
    'Conad Superstore': ['Conad Superstore S.R.L.', 'Conad Superstore 0412', 'Conad Superst0re', 'Conad Superstor'],
    'Lidl': ['Lidl Italia S.R.L.', 'Lidl Italia', 'Lidl 1123'],
    'Eurospin': ['Eurospin Sicilia S.P.A.', 'Eurospin Sicilia', 'Eur0spin'],
    'Despar': ['Despar Aligrup', 'Despar 027'],
    'Despar Express': ['Despar Express 112'],
    'Eni Station': ['Eni Station 4471', 'Enilive Station'],
    'Q8': ['Q8 Easy', 'Kuwait Petroleum Italia'],
    'Esso': ['Esso Viale Africa'],
    'Farmacia Centrale': ['Farmacia Centrale S.N.C.', 'Farmacia Centrale Dr.ssa Costa'],
    'Bar Centrale': ['Bar Centrale Di Russo', 'Bar Centrale S.A.S.'],
    'Pizzeria Bella Napoli': ['Pizzeria Bella Napoli S.R.L.S.', 'Bella Napoli'],
    'Trattoria da Nino': ['Trattoria Da Nino Di Leotta'],
    'Zara': ['Zara Italia S.R.L.'],
    'Decathlon': ['Decathlon Italia S.R.L.', 'Decathl0n'],
}


# --- Regole dell'isola (porting di lib/island/rules.dart) -------------------

def month_key(d: dt.date) -> int:
    return d.year * 100 + d.month


def month_start(k: int) -> dt.date:
    return dt.date(k // 100, k % 100, 1)


def add_months(k: int, n: int) -> int:
    y, m = divmod((k // 100) * 12 + (k % 100 - 1) + n, 12)
    return y * 100 + m + 1


def days_in_month(k: int) -> int:
    return (month_start(add_months(k, 1)) - month_start(k)).days


def months_between(a: int, b: int):
    m = a
    while m <= b:
        yield m
        m = add_months(m, 1)


HISTORY_DAYS, MIN_GAP, MAX_GAP = 90, 5, 10


def prudent_rate(records: int, days: int) -> float:
    if days <= 0 or records <= 0:
        return 0.0
    return max(0.0, (records - 2 * math.sqrt(records)) / days)


def gap_limit(rate: float) -> float:
    if rate < 0.01:
        return float(MAX_GAP)
    return min(max(math.log(3000 * rate) / rate, MIN_GAP), MAX_GAP)


def check_recording(month: int, dates, first: dt.date | None, until: dt.date | None = None) -> dict:
    """Come checkRecording: ritmo prudente dei 90 giorni prima, metà delle
    registrazioni attese, nessun buco più lungo di G giorni."""
    start = month_start(month).toordinal()
    end = start + days_in_month(month)
    if until is not None:
        end = max(start + 1, min(end, until.toordinal() + 1))
    if first is None or first.toordinal() >= end:
        return dict(rate=0.0, days=0, records=0, longest_gap=end - start, gap_allowed=gap_limit(0),
                    minimum=0, ok=False)
    f = first.toordinal()
    hist_start = max(start - HISTORY_DAYS, f)
    frm = max(start, f)
    history = records = 0
    days = set()
    for d in dates:
        n = d.toordinal()
        if hist_start <= n < start:
            history += 1
        if frm <= n < end:
            records += 1
            days.add(n)
    rate = prudent_rate(history, start - hist_start)
    longest = run = 0
    for n in range(frm, end):
        run = 0 if n in days else run + 1
        longest = max(longest, run)
    allowed = gap_limit(rate)
    minimum = math.ceil(rate * (end - frm) / 2)
    return dict(rate=rate, days=end - frm, records=records, longest_gap=longest, gap_allowed=allowed,
                minimum=minimum, ok=records > 0 and records >= minimum and longest <= allowed)


def evaluate_month(month: int, limits: dict[int, int], facts, first: dt.date | None,
                   until: dt.date | None = None) -> dict:
    """Come evaluateMonth. [facts]: (data, id categoria, centesimi)."""
    spent = sum(c for d, cat, c in facts if month_key(d) == month and cat in limits)
    rec = check_recording(month, [d for d, _, _ in facts], first, until)
    limit = sum(limits.values())
    within = limit > 0 and spent <= limit
    return dict(month=month, limit=limit, spent=spent, within=within, recording=rec,
                eligible=within and rec['ok'])


# --- Esercenti (porting di lib/receipt/categorizer.dart) ---------------------

_ACCENTS = str.maketrans('ÀÁÈÉÌÍÒÓÙÚ', 'AAEEIIOOUU')
_LEGAL = {'SRL', 'SRLS', 'SPA', 'SNC', 'SAS', 'SS', 'SCARL', 'SOC', 'COOP', 'DI', 'LTD', 'INC', 'LLC', 'CO',
          'SDN', 'BHD', 'PLT', 'ENTERPRISE', 'TRADING', 'GMBH', 'SA', 'SL'}


def normalize_text(s: str) -> str:
    t = s.upper().translate(_ACCENTS)
    t = t.replace('&', ' AND ')
    t = re.sub(r"[^A-Z0-9']+", ' ', t).replace("'", '')
    return re.sub(r'\s+', ' ', t).strip()


def merchant_key(merchant: str) -> str:
    t = normalize_text(merchant.replace('.', ''))
    words = [w for w in t.split(' ') if w and w not in _LEGAL and not w.isdigit()]
    t = ' '.join(words)
    return t[:40].strip() if len(t) > 40 else t


# --- Generatore --------------------------------------------------------------

class User:
    def __init__(self, seed: int = SEED):
        self.rng = np.random.default_rng(seed)
        self.rows: list[dict] = []

    # piccoli aiuti casuali
    def p(self, x: float) -> bool:
        return self.rng.random() < x

    def u(self, a: float, b: float) -> float:
        return round(float(self.rng.uniform(a, b)), 2)

    def ln(self, median: float, sigma: float) -> float:
        return round(float(median * math.exp(self.rng.normal(0, sigma))), 2)

    def pick(self, items, weights=None):
        i = self.rng.choice(len(items), p=None if weights is None else np.array(weights) / sum(weights))
        return items[i]

    def add(self, day, cat, merchant, euros, *, cash=False, scanned=False, note=''):
        if day < FIRST_DAY or day > LAST_DAY:
            return
        if scanned and merchant in OCR_VARIANTS and self.p(0.35):
            merchant = self.pick(OCR_VARIANTS[merchant])
        self.rows.append(dict(day=day, cat=cat, merchant=merchant, cents=int(round(euros * 100)),
                              cash=cash, scanned=scanned, note=note))


def daterange(a: dt.date, b: dt.date):
    for n in range(a.toordinal(), b.toordinal() + 1):
        yield dt.date.fromordinal(n)


def between(day, a, b):
    return a <= day <= b


VAC_2025 = (dt.date(2025, 8, 9), dt.date(2025, 8, 20))  # Puglia, registrata
VAC_2026 = (dt.date(2026, 8, 9), dt.date(2026, 8, 21))  # Calabria, non registrata
XMAS = (dt.date(2025, 12, 24), dt.date(2026, 1, 6))  # dai genitori
SICK = (dt.date(2026, 2, 9), dt.date(2026, 2, 15))  # influenza

GYM_MONTHS = ({202501, 202502, 202503, 202504, 202505, 202506, 202509, 202510, 202511, 202512}
              | {202601, 202602, 202603, 202604, 202605})

ENEL = {1: 68, 3: 62, 5: 51, 7: 92, 9: 106, 11: 58}  # bimestrali, più alte d'estate (condizionatore)
GAS = {2: 108, 4: 74, 6: 31, 8: 24, 10: 29, 12: 66}  # bimestrali, più alte d'inverno

# (data, categoria, esercente, euro, contanti, scontrino, nota)
ONE_OFFS = [
    (dt.date(2025, 2, 22), CASA, 'Ikea', 132.50, False, True, 'Libreria e lampada'),
    (dt.date(2025, 3, 12), TRASP, 'Assicurazione RC auto', 412.00, False, False, 'Rinnovo annuale'),
    (dt.date(2025, 3, 22), SVAGO, 'Teatro Massimo Bellini', 35.00, False, False, ''),
    (dt.date(2025, 4, 9), SALUTE, 'Studio Dentistico Greco', 90.00, False, True, 'Pulizia'),
    (dt.date(2025, 5, 20), TRASP, 'Bollo auto ACI', 186.40, False, False, ''),
    (dt.date(2025, 6, 10), SVAGO, 'Booking.com', 420.00, False, False, 'B&B in Puglia'),
    (dt.date(2025, 6, 14), TRASP, 'Officina Pappalardo', 240.00, False, True, 'Freni'),
    (dt.date(2025, 7, 19), SVAGO, 'Ticketone', 55.00, False, False, 'Concerto'),
    (dt.date(2025, 9, 27), CASA, 'Ikea', 64.90, False, True, ''),
    (dt.date(2025, 10, 11), SVAGO, 'B&B Ortigia', 95.00, False, False, 'Weekend a Siracusa'),
    (dt.date(2025, 10, 15), SALUTE, 'Studio Dentistico Greco', 120.00, False, True, 'Otturazione'),
    (dt.date(2025, 11, 8), SALUTE, 'Ottica Vision', 189.00, False, True, 'Occhiali nuovi'),
    (dt.date(2025, 11, 28), SHOP, 'Mediaworld', 249.00, False, True, 'Black Friday'),
    (dt.date(2026, 1, 23), TRASP, 'Officina Pappalardo', 165.00, False, True, 'Tagliando'),
    (dt.date(2026, 2, 24), SALUTE, 'Ticket ASP Catania', 36.15, False, True, 'Analisi'),
    (dt.date(2026, 3, 11), TRASP, 'Assicurazione RC auto', 438.00, False, False, 'Rinnovo annuale'),
    (dt.date(2026, 4, 11), CASA, 'Ikea', 89.00, False, True, ''),
    (dt.date(2026, 4, 14), SALUTE, 'Studio Dentistico Greco', 95.00, False, True, 'Pulizia'),
    (dt.date(2026, 4, 25), SVAGO, 'Airbnb', 140.00, False, False, 'Ponte del 25 aprile'),
    (dt.date(2026, 5, 9), SVAGO, 'Teatro Massimo Bellini', 35.00, False, False, ''),
    (dt.date(2026, 5, 18), TRASP, 'Bollo auto ACI', 186.40, False, False, ''),
    (dt.date(2026, 6, 3), SHOP, 'Mediaworld', 79.99, False, True, 'Cuffie'),
    (dt.date(2026, 6, 14), SVAGO, 'Booking.com', 560.00, False, False, 'Hotel in Calabria'),
    (dt.date(2026, 7, 25), SVAGO, 'Ticketone', 62.00, False, False, 'Concerto'),
    (dt.date(2026, 10, 20), SALUTE, 'Studio Dentistico Greco', 110.00, False, True, ''),
]
BIRTHDAYS = [dt.date(2025, 3, 3), dt.date(2025, 6, 21), dt.date(2025, 9, 12), dt.date(2026, 3, 3),
             dt.date(2026, 6, 20), dt.date(2026, 9, 12)]


def payday_factor(day: dt.date) -> float:
    """Stipendio il 27: un po' più di uscite dopo, un po' meno a fine mese."""
    if day.day >= 27 or day.day <= 4:
        return 1.15
    if 18 <= day.day <= 26:
        return 0.85
    return 1.0


def first_weekday_from(day: dt.date) -> dt.date:
    while day.weekday() >= 5:
        day += dt.timedelta(days=1)
    return day


def generate(user: User) -> list[dict]:
    p, u, ln, pick, add = user.p, user.u, user.ln, user.pick, user.add
    span = (LAST_DAY - FIRST_DAY).days / 365
    next_fuel = FIRST_DAY + dt.timedelta(days=3)
    next_barber = FIRST_DAY + dt.timedelta(days=12)
    # Una spesa grossa a settimana, quasi sempre il sabato; ogni tanto una seconda.
    big_days = set()
    monday = FIRST_DAY - dt.timedelta(days=FIRST_DAY.weekday())
    while monday <= LAST_DAY:
        big_days.add(monday + dt.timedelta(days=int(pick([4, 5, 6], [1, 7.5, 1.5]))))
        if p(0.1):
            big_days.add(monday + dt.timedelta(days=int(user.rng.integers(1, 4))))
        monday += dt.timedelta(days=7)

    for day in daterange(FIRST_DAY, LAST_DAY):
        wd = day.weekday()  # 0 lunedì … 6 domenica
        t = (day - FIRST_DAY).days / 365 / span  # 0 → 1 lungo tutto il periodo
        pay = payday_factor(day)
        dec = 1.4 if day.month == 12 and day.day <= 23 else 1.0
        if between(day, *VAC_2026):
            # In vacanza non registra nulla: né spese, né abbonamenti.
            if next_fuel <= day:
                next_fuel = VAC_2026[1] + dt.timedelta(days=2)
            continue
        away = between(day, *VAC_2025)
        xmas = between(day, *XMAS)
        sick = between(day, *SICK)

        # Fissi e ricorrenti (registrati a mano: non c'è scontrino).
        if day == first_weekday_from(day.replace(day=2)):
            add(day, CASA, 'Affitto', 400.00, note='Affitto')
        if day.day == 6:
            add(day, CASA, 'Fastweb', 29.95 if day >= dt.date(2026, 3, 1) else 27.95)
        if day.day == 9:
            add(day, SVAGO, 'Netflix', 15.49 if day >= dt.date(2026, 2, 1) else 13.99)
        if day.day == 14:
            add(day, CASA, 'Iliad', 9.99)
        if day.day == 17:
            add(day, SVAGO, 'Spotify', 10.99)
        if month_key(day) in GYM_MONTHS and day == first_weekday_from(day.replace(day=3)):
            add(day, SVAGO, 'Palestra FitLife', 39.00)
        if day.month in ENEL and day == first_weekday_from(day.replace(day=20)):
            add(day, CASA, 'Enel Energia', ENEL[day.month] * float(user.rng.uniform(0.92, 1.08)))
        if day.month in GAS and day == first_weekday_from(day.replace(day=22)):
            add(day, CASA, 'Eni Plenitude Gas', GAS[day.month] * float(user.rng.uniform(0.92, 1.08)))
        for (d, cat, m, eur, cash, scanned, note) in ONE_OFFS:
            if d == day:
                add(day, cat, m, eur, cash=cash, scanned=scanned, note=note)
        if day in BIRTHDAYS:
            add(day, ALTRO, 'Regalo compleanno', float(pick([20, 25, 30, 40, 50])), cash=p(0.6))

        if sick:
            if wd in (1, 4):
                add(day, SALUTE, 'Farmacia Centrale', u(8, 32), cash=p(0.4), scanned=True)
            next_fuel = max(next_fuel, SICK[1] + dt.timedelta(days=2))
            continue

        if away:  # vacanza in Puglia, registrata
            first, last = day == VAC_2025[0], day == VAC_2025[1]
            if first or last:
                add(day, TRASP, 'Autostrade per l\'Italia', u(14, 22), scanned=True)
                add(day, TRASP, 'Eni Station', float(pick([50, 60])), scanned=True)
                next_fuel = day + dt.timedelta(days=10)
            if p(0.6):
                add(day, RISTO, pick(['Bar del Porto', 'Lido Azzurro Bar', 'Pasticceria Monopoli']), u(5, 16),
                    cash=p(0.5), scanned=p(0.6))
            if p(0.9):
                add(day, RISTO, pick(['Trattoria Pugliese', 'Osteria del Borgo', 'Pizzeria Il Faro',
                                      'Ristorante Da Tonino']), u(28, 62), cash=p(0.3), scanned=True)
            if p(0.5):
                add(day, RISTO, 'Gelateria Riviera', u(3, 7), cash=True, scanned=p(0.3))
            if p(0.45):
                add(day, SVAGO, 'Lido Azzurro', float(pick([18, 20, 25])), cash=True)
            if p(0.2):
                add(day, SPESA, 'Conad City', u(8, 26), scanned=True)
            if p(0.12):
                add(day, SVAGO, 'Museo Castello Svevo', 10.00)
            continue

        # Trasporti
        if day >= next_fuel:
            station = pick(['Eni Station', 'Q8', 'Esso'], [5, 3, 2])
            eur = float(pick([30, 40, 50])) if p(0.6) else u(32, 58)
            add(day, TRASP, station, eur, cash=p(0.08), scanned=p(0.85))
            next_fuel = day + dt.timedelta(days=int(user.rng.integers(9, 16)))
        if wd < 5 and p(0.06):
            add(day, TRASP, 'Parcheggio Borsellino', u(1, 3.5), cash=p(0.5))
        if p(0.012):
            add(day, TRASP, 'Trenitalia', u(9, 34))

        # Spesa
        if not xmas:
            if day in big_days:
                m = pick(['Conad Superstore', 'Lidl', 'Eurospin', 'Despar'], [45, 30, 15, 10])
                add(day, SPESA, m, ln(54, 0.28) * (1.2 if day.month == 12 else 1.0), cash=p(0.1), scanned=p(0.92))
            if wd < 5 and p(0.22):
                m, lo, hi, cash = pick([('Panificio Santa Rita', 1.5, 6, 0.85),
                                        ('Frutta e Verdura da Turi', 3, 14, 0.85),
                                        ('Despar Express', 4, 22, 0.3)], [4, 3, 3])
                add(day, SPESA, m, u(lo, hi), cash=p(cash), scanned=p(0.5))
            if wd in (2, 3) and p(0.25):
                add(day, SPESA, 'Macelleria Russo', u(9, 28), cash=p(0.7), scanned=p(0.6))
            if wd == 5 and p(0.2):
                add(day, SPESA, 'Mercato di Piazza Carlo Alberto', u(6, 20), cash=True)

        # Ristoranti e bar
        coffee = (0.55 if wd < 5 else 0.2) * (1 - 0.45 * t) * (0.5 if xmas else 1)
        if p(coffee):
            price = float(pick([1.20, 1.50, 2.80, 3.50], [55, 15, 22, 8]))
            add(day, RISTO, pick(['Bar Centrale', 'Caffè Europa', 'Bar Ferrara'], [6, 2.5, 1.5]), price,
                cash=p(0.85 - 0.35 * t), scanned=p(0.25))
        if wd < 5 and not xmas and p(0.12):
            add(day, RISTO, 'Tavola Calda Etna', u(7.5, 12), cash=p(0.4), scanned=p(0.6))
        dinner = {4: 0.3, 5: 0.35}.get(wd, 0.05) * pay * dec * (1.6 if xmas else 1)
        if p(dinner):
            m, lo, hi = pick([('Pizzeria Bella Napoli', 18, 32), ('Trattoria da Nino', 25, 48), ('Sushi Ko', 28, 45),
                              ('Osteria Antica Marina', 35, 60), ("McDonald's", 8, 14), ('Kebab Istanbul', 6, 10)],
                             [5, 3, 2.5, 1, 1.5, 1.5])
            add(day, RISTO, m, u(lo, hi), cash=p(0.3), scanned=p(0.8))
        if wd in (4, 5) and p(0.12 * pay):
            add(day, RISTO, 'Bar Vespri', u(7, 14), cash=p(0.4), scanned=p(0.5))
        if 6 <= day.month <= 9 and p(0.12):
            add(day, RISTO, 'Gelateria Ciccio', u(2.5, 5), cash=p(0.8), scanned=p(0.3))

        # Salute
        if p(0.05 * (1.6 if day.month in (12, 1, 2) else 1)):
            add(day, SALUTE, pick(['Farmacia Centrale', 'Farmacia Dr. Leone'], [7, 3]), u(4, 28), cash=p(0.5),
                scanned=p(0.8))

        # Shopping
        if p(0.06 * pay):
            add(day, SHOP, 'Amazon', u(9, 65))
        saldi = 0.06 if (day.month == 1 and day.day >= 3) else 0.055 if day.month == 7 else 0.014
        if p(saldi * pay):
            add(day, SHOP, pick(['Zara', 'H&M', 'OVS', 'Decathlon'], [3, 3, 2, 2]), u(19, 79), scanned=p(0.8))
        if p(0.012):
            add(day, SHOP, 'Libreria Feltrinelli', u(12, 28), scanned=p(0.7))
        if p(0.01):
            add(day, SHOP, pick(['Sephora', 'Douglas']), u(15, 45), scanned=p(0.7))
        if day.month == 12 and 5 <= day.day <= 23 and p(0.28):
            add(day, SHOP, pick(['Amazon', 'Libreria Feltrinelli', 'Zara', 'Douglas', 'Bottega Artigiana']), u(15, 60),
                cash=p(0.15), scanned=p(0.5), note='Regalo di Natale')
        if day == dt.date(2025, 11, 28):
            add(day, SHOP, 'Amazon', 59.90, note='Black Friday')
            add(day, SHOP, 'Amazon', 34.99, note='Black Friday')

        # Svago
        if wd >= 4 and p(0.07 * pay):
            add(day, SVAGO, 'Cinema King', float(pick([7.5, 9.0, 15.0, 18.0])), scanned=p(0.4))
        if p(0.006):
            add(day, SVAGO, pick(['Steam', 'PlayStation Store']), float(pick([9.99, 19.99, 29.99, 69.99])))

        # Altro
        if day >= next_barber and wd < 6:
            add(day, ALTRO, 'Barbiere Salvo', 15.00, cash=True)
            next_barber = day + dt.timedelta(days=int(user.rng.integers(28, 39)))
        if p(0.01):
            add(day, ALTRO, 'Poste Italiane', u(2, 12), scanned=p(0.5))
        if p(0.015):
            add(day, ALTRO, 'Lavanderia Bolle', u(6, 12), cash=p(0.6))

    user.rows.sort(key=lambda r: r['day'])
    return user.rows


def recorded_at(user: User, r: dict) -> dt.datetime:
    """Quando la spesa è stata registrata: quasi sempre lo stesso giorno, a
    volte la domenica sera insieme alle altre, a volte qualche giorno dopo."""
    rng, day = user.rng, r['day']
    if r['cat'] == RISTO and r['cents'] < 500:
        hour = 8.6 if day.weekday() < 5 else 10.5
    elif r['cat'] == RISTO and r['cents'] < 1500:
        hour = 13.6
    elif r['cat'] == RISTO:
        hour = 22.2
    elif r['cat'] == SPESA:
        hour = 11.5 if day.weekday() >= 5 else 19.2
    else:
        hour = float(rng.uniform(9, 20))
    same = 0.68 if r['scanned'] else 0.75
    x = rng.random()
    if x < same:
        when = dt.datetime.combine(day, dt.time()) + dt.timedelta(hours=hour + abs(rng.normal(0.4, 0.5)))
    elif x < same + 0.2:
        sunday = day + dt.timedelta(days=(6 - day.weekday()))
        when = dt.datetime.combine(sunday, dt.time(21)) + dt.timedelta(minutes=int(rng.integers(0, 90)))
    else:
        when = dt.datetime.combine(day + dt.timedelta(days=int(rng.integers(1, 4))), dt.time(20)) \
            + dt.timedelta(minutes=int(rng.integers(0, 180)))
    when = min(when, dt.datetime.combine(day, dt.time(23, 59)) + dt.timedelta(days=6))
    if when > NOW:
        when = dt.datetime.combine(day, dt.time(21, 15))
    return when.replace(microsecond=0)


def fake_ocr(r: dict, merchant: str) -> str:
    euros = f"{r['cents'] / 100:.2f}".replace('.', ',')
    pay = 'CONTANTI' if r['cash'] else 'PAGAMENTO ELETTRONICO'
    return (f"{merchant.upper()}\nDOCUMENTO COMMERCIALE\n{r['day']:%d-%m-%Y}\n"
            f"TOTALE COMPLESSIVO {euros}\n{pay} {euros}")


def main(out: Path) -> None:
    user = User()
    rows = generate(user)
    out.mkdir(parents=True, exist_ok=True)

    expenses = []
    for i, r in enumerate(rows, start=1):
        expenses.append(dict(
            id=i, amount_cents=r['cents'], date=f"{r['day']:%Y-%m-%d}T12:00:00", merchant=r['merchant'],
            category_id=r['cat'], account_id=CASH if r['cash'] else CARD, note=r['note'],
            receipt_path=f"receipts/{uuid.UUID(bytes=user.rng.bytes(16), version=4)}.jpg"
            if r['scanned'] else '',
            ocr_text=fake_ocr(r, r['merchant']) if r['scanned'] else '',
            created_at=recorded_at(user, r).isoformat()))

    # Regole esercente → categoria, come learnMerchant, in ordine di registrazione.
    rules: dict[str, dict] = {}
    for e in sorted(expenses, key=lambda e: e['created_at']):
        key = merchant_key(e['merchant'])
        if not key:
            continue
        old = rules.get(key)
        hits = old['hits'] + 1 if old and old['category_id'] == e['category_id'] else 1
        rules[key] = dict(merchant_key=key, category_id=e['category_id'], hits=hits, updated_at=e['created_at'])

    # Isola: prima apertura l'8 novembre 2026; c'erano spese da gennaio.
    limits = {c: v * 100 for c, v in LIMITS_EUR.items()}
    facts = [(dt.date.fromisoformat(e['date'][:10]), e['category_id'], e['amount_cents']) for e in expenses]
    first = min(d for d, _, _ in facts)
    gift = add_months(month_key(ISLAND_UPDATE.date()), -1)
    start = min(gift, max(month_key(min(d for d, _, _ in facts if d.year == 2026)), 202601))
    snapshots = [dict(month=m, limits=json.dumps({str(k): v for k, v in limits.items()}, separators=(',', ':')))
                 for m in months_between(start, month_key(ISLAND_UPDATE.date()))]
    plants = ['olive', 'lemon', 'almond', 'pricklyPear', 'jasmine', 'bougainvillea', 'orange', 'fig', 'oleander']
    plantings, slot = [], 0
    for m in months_between(start, gift):
        res = evaluate_month(m, limits, facts, first)
        if res['eligible'] or m == gift:
            plantings.append(dict(month=m, plant=plants[slot % len(plants)], slot=slot,
                                  gift=int(m == gift and not res['eligible']),
                                  planted_at=(ISLAND_UPDATE + dt.timedelta(minutes=2 * slot + 1)).isoformat()))
            slot += 1

    def write(name, fields, items):
        with open(out / f'{name}.csv', 'w', newline='', encoding='utf-8') as f:
            w = csv.DictWriter(f, fieldnames=fields)
            w.writeheader()
            w.writerows(items)

    write('accounts', ['id', 'name', 'kind', 'sort_order', 'archived'],
          [dict(id=CARD, name='Carta', kind='card', sort_order=0, archived=0),
           dict(id=CASH, name='Contanti', kind='cash', sort_order=1, archived=0)])
    write('categories', ['id', 'name', 'icon', 'color', 'keywords', 'sort_order', 'archived', 'monthly_limit_cents'],
          [dict(id=i, name=n, icon=ic, color=f'#{c & 0xFFFFFF:06X}', keywords=kw, sort_order=i - 1, archived=0,
                monthly_limit_cents=limits.get(i, '')) for i, n, ic, c, kw in CATEGORIES])
    write('expenses', list(expenses[0].keys()), expenses)
    write('merchant_rules', ['merchant_key', 'category_id', 'hits', 'updated_at'], list(rules.values()))
    write('limit_snapshots', ['month', 'limits'], snapshots)
    write('plantings', ['month', 'plant', 'slot', 'gift', 'planted_at'], plantings)
    write('settings', ['key', 'value'], [dict(key='island_start', value=str(start)),
                                         dict(key='island_gift', value=str(gift))])
    print(f'{len(expenses)} spese dal {first} al {max(d for d, _, _ in facts)}, '
          f'{len(rules)} esercenti imparati, {len(plantings)} piante → {out}')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(Path(sys.argv[1]))
