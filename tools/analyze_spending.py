#!/usr/bin/env python3
"""Analisi delle spese di Receipt: legge i CSV di tools/make_synthetic_user.py
(le tabelle dell'app) e scrive analysis.json con i numeri per i grafici.

    python3 tools/analyze_spending.py datasets/synthetic_user
    python3 tools/analyze_spending.py datasets/synthetic_user --forecast   # solo la previsione dell'app

Cosa calcola:
  - riepilogo, calendario giornaliero, settimana tipo, anno su anno;
  - ritmo dentro il mese e quanto sbagliano due previsioni di fine mese;
  - spese ricorrenti trovate dalla cronologia (periodo, importo, aumenti,
    mesi mancanti, abbonamenti interrotti);
  - mesi dell'isola con le regole vere, e quanti si perdono per una sola
    spesa straordinaria;
  - esercenti per frequenza e scontrino medio;
  - abitudini di registrazione (ritardo, contanti, piccole spese);
  - il suggerimento della categoria rigiocato spesa per spesa;
  - una simulazione Monte Carlo della regola "registrato bene" su utenti
    finti con ritmi diversi.
"""
from __future__ import annotations

import datetime as dt
import json
import math
import sys
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).parent))
import make_synthetic_user as rules  # noqa: E402  (regole dell'isola e merchant_key)

TODAY = dt.date(2026, 11, 10)
MONTHS_IT = ['gen', 'feb', 'mar', 'apr', 'mag', 'giu', 'lug', 'ago', 'set', 'ott', 'nov', 'dic']


def load(folder: Path):
    e = pd.read_csv(folder / 'expenses.csv', parse_dates=['date', 'created_at'], keep_default_na=False)
    cats = pd.read_csv(folder / 'categories.csv', keep_default_na=False)
    e['day'] = e['date'].dt.date
    e['eur'] = e['amount_cents'] / 100
    e['month'] = e['date'].dt.year * 100 + e['date'].dt.month
    e['cash'] = e['account_id'] == 2
    e['scanned'] = e['receipt_path'] != ''
    e['key'] = e['merchant'].map(rules.merchant_key)
    limits = {int(r.id): int(r.monthly_limit_cents) for r in cats.itertuples() if r.monthly_limit_cents != ''}
    return e, cats, limits


def mlabel(m: int) -> str:
    return f"{MONTHS_IT[m % 100 - 1]} {str(m // 100)[2:]}"


# --- Riepilogo, calendario, settimana, anno su anno ---------------------------

def overview(e, cats):
    closed = e[e['month'] < 202611]
    n_months = closed['month'].nunique()
    monthly = closed.groupby('month')['eur'].sum()
    return dict(
        expenses=int(len(e)), first=str(e['day'].min()), last=str(e['day'].max()),
        total=round(e['eur'].sum(), 2), months=n_months,
        monthly_avg=round(monthly.mean(), 2), monthly_median=round(monthly.median(), 2),
        scanned_share=round(e['scanned'].mean(), 3), merchants=int(e['key'].nunique()),
        per_day=round(len(e) / ((e['day'].max() - e['day'].min()).days + 1), 2),
        categories=[dict(id=int(r.id), name=r.name, color=r.color) for r in cats.itertuples()],
    )


def calendar(e):
    daily = e.groupby('day')['eur'].sum()
    days = []
    d = e['day'].min()
    while d <= e['day'].max():
        days.append(dict(d=str(d), v=round(float(daily.get(d, 0.0)), 2)))
        d += dt.timedelta(days=1)
    return days


def week_profile(e, cats):
    """Media in euro per ogni giorno della settimana, per categoria (affitto escluso: è fisso)."""
    v = e[e['merchant'] != 'Affitto']
    span = pd.date_range(e['day'].min(), e['day'].max())
    n_weekday = Counter(d.weekday() for d in span)
    out = []
    for c in cats.itertuples():
        s = v[v['category_id'] == c.id].groupby(v['date'].dt.weekday)['eur'].sum()
        out.append(dict(cat=c.name, values=[round(float(s.get(w, 0)) / n_weekday[w], 2) for w in range(7)]))
    tot = v.groupby(v['date'].dt.weekday)['eur'].sum()
    share_sat = float(tot.get(5, 0) / tot.sum())
    return dict(rows=out, saturday_share=round(share_sat, 3))


def year_over_year(e, cats):
    """Febbraio-ottobre 2025 contro febbraio-ottobre 2026: il 2025 parte dall'8
    gennaio, senza l'affitto di quel mese."""
    rows = []
    for c in cats.itertuples():
        x = e[e['category_id'] == c.id]
        a = x[(x['month'] >= 202502) & (x['month'] <= 202510)]['eur'].sum()
        b = x[(x['month'] >= 202602) & (x['month'] <= 202610)]['eur'].sum()
        rows.append(dict(cat=c.name, y2025=round(a, 2), y2026=round(b, 2), delta=round(b - a, 2)))
    return rows


# --- Ritmo del mese e previsione di fine mese --------------------------------

def month_pace(e, limits, skip_one_offs=False):
    """Speso cumulato giorno per giorno nelle categorie con limite."""
    v = e[e['category_id'].isin(limits)]
    if skip_one_offs:
        v = v[~v['one_off']]
    out = {}
    for m in sorted(v['month'].unique()):
        x = v[v['month'] == m]
        days = rules.days_in_month(int(m))
        by_day = x.groupby(x['date'].dt.day)['eur'].sum()
        last = days if m < 202611 else TODAY.day - 1
        cum, run = [], 0.0
        for d in range(1, last + 1):
            run += float(by_day.get(d, 0))
            cum.append(round(run, 2))
        out[int(m)] = cum
    return out


def forecast_errors(pace, limit_eur):
    """Previsione del totale del mese al giorno d: (a) ritmo lineare,
    (b) speso finora + quanto si spende di solito dal giorno d alla fine
    (mediana dei 6 mesi prima). Errore assoluto medio in euro, mesi chiusi
    dal 2025-08 (servono 6 mesi di storia)."""
    months = sorted(m for m in pace if m < 202611)
    res = {'linear': defaultdict(list), 'profile': defaultdict(list), 'limit_hits': []}
    for i, m in enumerate(months):
        if i < 6:
            continue
        full = pace[m]
        n = len(full)
        hist = [pace[h] for h in months[i - 6:i]]
        for d in (5, 10, 15, 20, 25):
            now = full[d - 1]
            linear = now / d * n
            rest = float(np.median([h[-1] - h[min(d, len(h)) - 1] for h in hist]))
            profile = now + rest
            res['linear'][d].append(abs(linear - full[-1]))
            res['profile'][d].append(abs(profile - full[-1]))
    return {
        'days': [5, 10, 15, 20, 25],
        'linear': [round(float(np.mean(res['linear'][d])), 1) for d in (5, 10, 15, 20, 25)],
        'profile': [round(float(np.mean(res['profile'][d])), 1) for d in (5, 10, 15, 20, 25)],
        'months': len(res['linear'][5]),
        'limit': limit_eur,
    }


def lad_line(x: np.ndarray, y: np.ndarray, rounds: int = 50) -> tuple[float, float]:
    """Retta y = a + b·x con la regressione mediana (minimi valori assoluti),
    per minimi quadrati ripesati: ogni punto pesa 1/|residuo| (almeno 1 €).
    Una spesa enorme sposta poco la retta."""
    A = np.c_[np.ones_like(x), x]
    w = np.ones_like(y)
    for _ in range(rounds):
        a, b = np.linalg.lstsq(A * w[:, None], y * w, rcond=None)[0]
        w = 1 / np.sqrt(np.maximum(np.abs(y - (a + b * x)), 1.0))
    return float(a), float(b)


def days_left_model(pace, history=12, band=(5, 95)):
    """"A questo ritmo" (docs/IDEAS.md): quello che resta da spendere nel mese
    è a + b × giorni rimasti, stimato con la regressione mediana su ogni giorno
    degli ultimi [history] mesi chiusi, straordinarie comprese. La fascia sono
    i percentili [band] dei residui dei giorni con ±2 giorni rimasti.
    Errore medio sul totale vero dei mesi chiusi che hanno almeno 6 mesi
    prima, e quante volte quel totale cade nella fascia."""
    months = sorted(m for m in pace if m < 202611)

    def points(ms):
        x, y = [], []
        for m in ms:
            p, n = pace[m], len(pace[m])
            for d in range(1, n):
                x.append(n - d)
                y.append(p[-1] - p[d - 1])
        return np.array(x, float), np.array(y, float)

    days = [5, 10, 15, 20, 25]
    errors, inside, width = {d: [] for d in days}, [], []
    for i, m in enumerate(months):
        if i < 6:
            continue
        x, y = points(months[max(0, i - history):i])
        a, b = lad_line(x, y)
        res = y - (a + b * x)
        p, n = pace[m], len(pace[m])
        for d in days:
            left = n - d
            guess = p[d - 1] + a + b * left
            lo, hi = np.percentile(res[np.abs(x - left) <= 2], band)
            errors[d].append(abs(guess - p[-1]))
            inside.append(guess + lo <= p[-1] <= guess + hi)
            width.append(hi - lo)
    x, y = points(months[-history:])
    a, b = lad_line(x, y)
    return dict(days=days, error=[round(float(np.mean(errors[d])), 1) for d in days], months=len(errors[5]),
                band=list(band), inside=round(float(np.mean(inside)), 3), width=round(float(np.mean(width))),
                a=round(a, 2), b=round(b, 2))


# Le spese fisse del generatore: nell'app sarebbero spese con "Ripeti".
SYNTHETIC_RECURRING = {'Affitto', 'Fastweb', 'Iliad', 'Netflix', 'Spotify', 'Palestra FitLife'}


def past_months_model(e, recurring=SYNTHETIC_RECURRING, histories=(1, 3, 12), big_share=0.2, sims=1000):
    """Il modello dell'app (lib/data/forecast.dart, docs/FORECAST.md), tutte le
    categorie: speso + mediana di quanto i mesi passati hanno speso da quel
    giorno a fine mese (senza ricorrenti né spese grosse) + le grosse dello
    stesso mese dell'anno prima + le ricorrenti in arrivo. Fascia 10-90%: il
    resto del mese ricomposto con giorni passati dello stesso giorno della
    settimana. Errore medio e quante volte il totale cade nella fascia, per
    quanti mesi di storia."""
    import calendar as cal
    import random
    e = e.assign(day=e['date'].dt.day, rec=e['merchant'].isin(recurring))
    months = sorted(m for m in e['month'].unique() if m < 202611)
    by = {m: e[e['month'] == m] for m in months}
    nd = lambda m: cal.monthrange(m // 100, m % 100)[1]  # noqa: E731
    total = {m: by[m]['eur'].sum() for m in months}

    def forecast(m, d, hist):
        x = by[m]
        spent = x[x['day'] <= d]['eur'].sum()
        big = big_share * float(np.median([by[h][~by[h]['rec']]['eur'].sum() for h in hist]))
        rest = float(np.median([by[h][~by[h]['rec'] & (by[h]['eur'] < big) & (by[h]['day'] > d)]['eur'].sum()
                                for h in hist]))
        ly = by.get(m - 100) if (m - 100) in hist else None
        big_ly = 0.0 if ly is None else ly[~ly['rec'] & (ly['eur'] >= big) & (ly['day'] > d)]['eur'].sum()
        rec = x[x['rec'] & (x['day'] > d)]['eur'].sum()
        pool = defaultdict(list)
        for h in hist:
            daily = by[h][~by[h]['rec']].groupby('day')['eur'].sum()
            for k in range(1, nd(h) + 1):
                pool[cal.weekday(h // 100, h % 100, k)].append(float(daily.get(k, 0)))
        rng = random.Random(int(m) * 100 + d)
        rests = sorted(sum(rng.choice(pool[cal.weekday(m // 100, m % 100, k)]) for k in range(d + 1, nd(m) + 1))
                       for _ in range(sims))
        expected = spent + rest + big_ly + rec
        low = min(expected, spent + rec + rests[round((sims - 1) * 0.1)])
        high = max(expected, spent + rec + big_ly + rests[round((sims - 1) * 0.9)])
        return expected, low, high

    days = [5, 10, 15, 20, 25]
    out = []
    for n_hist in histories:
        errors, inside, width = defaultdict(list), [], []
        tests = [m for i, m in enumerate(months) if i >= n_hist and (n_hist < 12 or m >= 202601)]
        for m in tests:
            i = months.index(m)
            hist = months[i - n_hist:i]
            for d in days:
                c, lo, hi = forecast(m, d, hist)
                errors[d].append(abs(c - total[m]))
                inside.append(lo <= total[m] <= hi)
                width.append(hi - lo)
        out.append(dict(history=n_hist, months=len(tests), days=days,
                        error=[round(float(np.mean(errors[d]))) for d in days],
                        inside=round(float(np.mean(inside)), 3), width=round(float(np.mean(width)))))
    return out


def current_projection(pace, limit_eur):
    """Il mese in corso: speso finora + quanto si è speso di solito (mediana
    dei 6 mesi prima) da oggi a fine mese, giorno per giorno; la fascia è
    tra il 20° e l'80° percentile."""
    months = sorted(m for m in pace if m < 202611)[-6:]
    now = pace[202611]
    d, n = len(now), rules.days_in_month(202611)

    def rest(h, k):
        return pace[h][min(k, len(pace[h])) - 1] - pace[h][d - 1]

    curve = [round(now[-1] + float(np.median([rest(h, k) for h in months])), 2) for k in range(d, n + 1)]
    ends = [rest(h, n) for h in months]
    return dict(day=d, days=n, spent=now[-1], projected=curve[-1],
                low=round(now[-1] + float(np.percentile(ends, 20)), 2),
                high=round(now[-1] + float(np.percentile(ends, 80)), 2), curve=curve, limit=limit_eur)


# --- Spese ricorrenti ---------------------------------------------------------

def recurring(e):
    """Esercenti con importo stabile e intervallo regolare (~mensile o
    ~bimestrale). Niente regole scritte a mano per esercente: solo date e
    importi. Trova anche aumenti di prezzo, mesi saltati e interruzioni."""
    found = []
    for key, x in e.groupby('key'):
        if len(x) < 4 or not key:
            continue
        x = x.sort_values('day')
        dates = list(x['day'])
        gaps = np.diff([d.toordinal() for d in dates])
        med = float(np.median(gaps))
        if 26 <= med <= 35:
            period, label = 30.4, 'mensile'
        elif 55 <= med <= 66:
            period, label = 60.9, 'bimestrale'
        else:
            continue
        regular = np.mean(np.abs(gaps / period - np.round(gaps / period)) < 0.2)
        if regular < 0.8:
            continue
        amounts = x['eur'].to_numpy()
        cv = float(np.std(amounts) / np.mean(amounts))
        day_sd = float(np.std([d.day for d in dates]))
        kind = 'abbonamento' if cv < 0.06 and day_sd < 3 else 'bolletta' if day_sd < 4 else 'abitudine'
        # Aumenti: un nuovo importo che resta per almeno 2 volte.
        changes = []
        if kind == 'abbonamento':
            for i in range(1, len(amounts) - 1):
                if abs(amounts[i] - amounts[i - 1]) > 0.009 and abs(amounts[i + 1] - amounts[i]) < 0.009:
                    changes.append(dict(day=str(dates[i]), old=float(amounts[i - 1]), new=float(amounts[i])))
        # Importo tipico: l'ultimo per un abbonamento, la media dell'ultimo
        # anno per una bolletta (cambia con le stagioni).
        last_year = amounts[-round(365 / period):]
        typical = round(float(np.median(amounts[-3:]) if kind == 'abbonamento' else np.mean(last_year)), 2)
        # Mesi saltati: un intervallo lungo il doppio del periodo.
        missing = []
        for a, g in zip(dates[:-1], gaps):
            k = round(g / period)
            for j in range(1, k):
                guess = a + dt.timedelta(days=round(j * period))
                if (TODAY - guess).days > 0:
                    missing.append(str(guess))
        last = dates[-1]
        overdue = (TODAY - last).days > 1.6 * period
        found.append(dict(
            merchant=x['merchant'].mode().iloc[0], key=key, cat=int(x['category_id'].iloc[0]),
            period=label, kind=kind, count=len(x), typical=typical,
            monthly_cost=round(typical * 30.4 / period, 2),
            dates=[str(d) for d in dates], amounts=[float(a) for a in amounts],
            changes=changes, missing=[m for m in missing if len(missing) < 6],
            stopped=str(last) if overdue else None,
        ))
    order = {'abbonamento': 0, 'bolletta': 1, 'abitudine': 2}
    found.sort(key=lambda r: (order[r['kind']], -r['monthly_cost']))
    return found


# --- Isola e spese straordinarie ---------------------------------------------

def one_off_mask(e, limits):
    """Straordinaria: una spesa da almeno 100 € e almeno un quarto del limite
    della sua categoria, da un esercente visto al massimo 4 volte in tutto
    (assicurazione, bollo, officina, hotel; non la spesa grossa al Lidl)."""
    seen = e.groupby('key')['key'].transform('size')
    lim = e['category_id'].map(limits)
    return lim.notna() & (e['amount_cents'] >= 10000) & (e['amount_cents'] >= lim * 0.25) & (seen <= 4)


def island(e, limits):
    facts = [(d, int(c), int(a)) for d, c, a in zip(e['day'], e['category_id'], e['amount_cents'])]
    first = min(f[0] for f in facts)
    limit_total = sum(limits.values())
    out = []
    v = e[e['category_id'].isin(limits)]
    for m in rules.months_between(202502, 202610):
        r = rules.evaluate_month(m, limits, facts, first)
        x = v[v['month'] == m]
        big = x[x['one_off']]
        extra = int(big['amount_cents'].sum())
        if r['eligible']:
            status = 'planted'
        elif not r['within'] and r['spent'] - extra <= limit_total:
            status = 'one_off'
        elif not r['within']:
            status = 'over'
        else:
            status = 'not_recorded'
        rec = r['recording']
        out.append(dict(month=m, label=mlabel(m), spent=round(r['spent'] / 100, 2), limit=limit_total / 100,
                        extra=round(extra / 100, 2),
                        extra_items=[dict(merchant=a, eur=round(b / 100, 2))
                                     for a, b in zip(big['merchant'], big['amount_cents'])],
                        status=status, gift=(m == 202610 and not r['eligible']), island=m >= 202601,
                        records=rec['records'], minimum=rec['minimum'], gap=rec['longest_gap'],
                        gap_allowed=round(rec['gap_allowed'], 1), rate=round(rec['rate'], 2)))
    return out


def annual_costs(e):
    """Spese grosse che tornano negli stessi mesi ogni anno (una o due volte
    l'anno): da mettere da parte un po' ogni mese."""
    rows = []
    for key, x in e.groupby('key'):
        if not key or (x['eur'] < 80).any():
            continue
        by_year = x.groupby(x['day'].map(lambda d: d.year))
        if by_year.ngroups < 2 or by_year.size().max() > 2:
            continue
        y25 = [d.month for d in x['day'] if d.year == 2025]
        y26 = [d.month for d in x['day'] if d.year == 2026]
        if not all(any(abs(a - b) <= 1 for b in y25) for a in y26):
            continue
        per_year = len(y26)
        last = x.sort_values('day').tail(per_year)
        rows.append(dict(merchant=x['merchant'].iloc[0], per_year=per_year,
                         yearly=round(float(last['eur'].sum()), 2),
                         months=[MONTHS_IT[m - 1] for m in sorted(y26)]))
    rows.sort(key=lambda r: -r['yearly'])
    total = sum(r['yearly'] for r in rows)
    return dict(items=rows, total=round(total, 2), per_month=round(total / 12, 2))


# --- Esercenti ----------------------------------------------------------------

def merchants(e, cats):
    name = {int(r.id): r.name for r in cats.itertuples()}
    g = e.groupby('key').agg(n=('eur', 'size'), total=('eur', 'sum'), avg=('eur', 'mean'),
                             merchant=('merchant', lambda s: s.mode().iloc[0]),
                             cat=('category_id', lambda s: int(s.mode().iloc[0])))
    g = g[g['n'] >= 3].sort_values('total', ascending=False)
    years = ((e['day'].max() - e['day'].min()).days + 1) / 365
    return [dict(merchant=r.merchant, n=int(r.n), total=round(r.total, 2), avg=round(r.avg, 2),
                 per_year=round(r.total / years, 2), cat=name[r.cat]) for r in g.itertuples()]


# --- Registrazioni ------------------------------------------------------------

def recording(e):
    lag_days = (e['created_at'].dt.normalize() - e['date'].dt.normalize()).dt.days
    sunday_batch = (e['created_at'].dt.weekday == 6) & (e['created_at'].dt.hour >= 21) & (lag_days > 0)
    lag = dict(same_day=float((lag_days == 0).mean()), sunday=float(sunday_batch.mean()),
               later=float(((lag_days > 0) & ~sunday_batch).mean()))
    hours = e[lag_days == 0]['created_at'].dt.hour.value_counts().sort_index()
    monthly = []
    for m, x in e[e['month'] < 202611].groupby('month'):
        small = x[x['eur'] < 5]
        monthly.append(dict(month=int(m), label=mlabel(int(m)), records=int(len(x)), small=int(len(small)),
                            cash_share=round(float(x['cash'].mean()), 3),
                            cash_eur_share=round(float(x[x['cash']]['eur'].sum() / x['eur'].sum()), 3),
                            scanned=round(float(x['scanned'].mean()), 3)))
    return dict(lag={k: round(v, 3) for k, v in lag.items()},
                hours=[dict(h=int(h), n=int(n)) for h, n in hours.items()], monthly=monthly)


# --- Suggerimento della categoria rigiocato -----------------------------------

def _lev(a: str, b: str) -> int:
    prev = list(range(len(b) + 1))
    for i in range(1, len(a) + 1):
        cur = [i] + [0] * len(b)
        for j in range(1, len(b) + 1):
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] != b[j - 1]))
        prev = cur
    return prev[-1]


def _contains_word(hay: str, kw: str) -> bool:
    return (' ' + hay).find(' ' + kw) >= 0 if len(kw) >= 5 else (' ' + hay + ' ').find(' ' + kw + ' ') >= 0


def suggest(merchant: str, ocr: str, learned: dict, kw: list) -> tuple[int | None, str, str]:
    """Come suggestCategory in lib/receipt/categorizer.dart."""
    key = rules.merchant_key(merchant)
    if key:
        if key in learned:
            return learned[key], 'learned', key
        best, score = None, 0.0
        for r in learned:
            if len(r) < 4 or len(key) < 4:
                continue
            s = 0.9 if key.startswith(r) or r.startswith(key) else 1 - _lev(key, r) / max(len(key), len(r))
            if s > score:
                best, score = r, s
        if best is not None and score >= 0.8:
            return learned[best], 'learned', best
    name, body = rules.normalize_text(merchant), rules.normalize_text(ocr)
    best_id, best_pts, best_kw = None, 0, ''
    for cid, words in kw:
        hits = [w for w in words if _contains_word(name, w) or _contains_word(body, w)]
        pts = sum(3 if _contains_word(name, w) else 1 for w in hits)
        if pts > best_pts:
            best_id, best_pts, best_kw = cid, pts, hits[0]
    return (best_id, 'keyword', best_kw) if best_id is not None else (None, 'none', '')


def categorizer(e, cats):
    """Rigioca il suggerimento della categoria nell'ordine in cui le spese sono
    state registrate, imparando come learnMerchant."""
    kw = [(int(r.id), [rules.normalize_text(k) for k in r.keywords.split(',') if k.strip()])
          for r in cats.itertuples()]
    name = {int(r.id): r.name for r in cats.itertuples()}
    learned: dict[str, int] = {}
    outcomes, cases = [], {}
    for x in e.sort_values('created_at').itertuples():
        cid, src, why = suggest(x.merchant, x.ocr_text, learned, kw)
        ok = cid == x.category_id
        first = x.key not in learned
        outcomes.append((first, src, ok))
        if not ok and (x.merchant, src) not in cases:
            cases[(x.merchant, src)] = dict(merchant=x.merchant, source=src, matched=why,
                                            suggested=name.get(cid, '-'), actual=name[int(x.category_id)])
        if x.key:
            learned[x.key] = x.category_id
    df = pd.DataFrame(outcomes, columns=['first', 'source', 'ok'])
    first = df[df['first']]
    return dict(
        total=int(len(df)), ok=round(float(df['ok'].mean()), 3),
        first_time=int(len(first)), first_time_ok=round(float(first['ok'].mean()), 3),
        repeat_ok=round(float(df[~df['first']]['ok'].mean()), 3),
        by_source={k: int(v) for k, v in first.groupby('source').size().items()},
        cases=list(cases.values()),
    )


# --- Simulazione della regola "registrato bene" ------------------------------

def _month_stats(counts: np.ndarray, start: int, n_days: int) -> tuple[float, int, int]:
    """Ritmo prudente dei 90 giorni prima, registrazioni e buco più lungo del mese."""
    rate = rules.prudent_rate(int(counts[start - 90:start].sum()), 90)
    month = counts[start:start + n_days]
    longest = run = 0
    for c in month:
        run = 0 if c else run + 1
        longest = max(longest, run)
    return rate, int(month.sum()), longest


def _passes(rate: float, records: int, longest: int, n_days: int, min_gap: float) -> bool:
    allowed = rules.MAX_GAP if rate < 0.01 else min(max(math.log(3000 * rate) / rate, min_gap), rules.MAX_GAP)
    return records > 0 and records >= math.ceil(rate * n_days / 2) and longest <= allowed


def simulate_rule(seed=7, users=1500):
    """Utenti finti che registrano tutto, con ritmi diversi: ogni mese negato
    dal controllo delle registrazioni è un falso allarme. Scenari:
      - poisson: ogni giorno uguale (l'ipotesi della regola);
      - irregolare: settimane più piene e più vuote (moltiplicatore della
        settimana gamma, forma 4: ±50%); irregolare_forte con forma 2 (±70%);
      - viaggio: come poisson, ma in un mese dell'anno 7 giorni di fila senza
        registrare (una settimana via).
    Due regole sugli stessi utenti: buco tollerato tra 5 e 10 giorni (fino
    alla 0.4.1) e tra 8 e 10 (quella di oggi)."""
    rng = np.random.default_rng(seed)
    lambdas = [0.5, 0.75, 1.0, 1.5, 2.0, 3.0]
    months = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    total = 90 + sum(months)
    kinds = ['poisson', 'irregolare', 'irregolare_forte', 'viaggio']
    gaps = {'min5': 5, 'min8': 8}
    year_any = {k: {g: [] for g in gaps} for k in kinds}
    month_denied = {k: {g: [] for g in gaps} for k in kinds}
    for lam in lambdas:
        for kind in kinds:
            denied = {g: 0 for g in gaps}
            hit_years = {g: 0 for g in gaps}
            for _ in range(users):
                rate = np.full(total, lam)
                if kind.startswith('irregolare'):
                    shape = 4.0 if kind == 'irregolare' else 2.0
                    weeks = rng.gamma(shape, 1 / shape, size=total // 7 + 1)
                    rate = rate * np.repeat(weeks, 7)[:total]
                counts = rng.poisson(rate)
                trip = int(rng.integers(0, 12)) if kind == 'viaggio' else -1
                start, hit = 90, {g: False for g in gaps}
                for i, n in enumerate(months):
                    if i == trip:
                        off = start + int(rng.integers(0, n - 7))
                        counts[off:off + 7] = 0
                    r, rec, longest = _month_stats(counts, start, n)
                    for g, mg in gaps.items():
                        if not _passes(r, rec, longest, n, mg):
                            denied[g] += 1
                            hit[g] = True
                    start += n
                for g in gaps:
                    hit_years[g] += hit[g]
            for g in gaps:
                month_denied[kind][g].append(round(denied[g] / (users * 12), 4))
                year_any[kind][g].append(round(hit_years[g] / users, 4))
    curve = [dict(rate=float(r), min5=round(10.0 if r < 0.01 else min(max(math.log(3000 * r) / r, 5), 10), 2),
                  min8=round(rules.gap_limit(float(r)), 2))
             for r in np.round(np.arange(0.1, 3.01, 0.05), 2)]
    return dict(lambdas=lambdas, month_denied=month_denied, year_any=year_any, users=users, gap_curve=curve)


def main(folder: Path):
    e, cats, limits = load(folder)
    e['one_off'] = one_off_mask(e, limits)
    limit_eur = sum(limits.values()) / 100
    pace = month_pace(e, limits)
    result = dict(
        generated=str(TODAY),
        overview=overview(e, cats),
        limits={str(k): v / 100 for k, v in limits.items()},
        calendar=calendar(e),
        week=week_profile(e, cats),
        yoy=year_over_year(e, cats),
        pace={str(k): v for k, v in pace.items()},
        forecast=forecast_errors(pace, limit_eur),
        forecast_no_one_offs=forecast_errors(month_pace(e, limits, skip_one_offs=True), limit_eur),
        days_left=days_left_model(pace),
        projection=current_projection(pace, limit_eur),
        recurring=recurring(e),
        island=island(e, limits),
        annual=annual_costs(e),
        merchants=merchants(e, cats),
        recording=recording(e),
        categorizer=categorizer(e, cats),
        simulation=simulate_rule(),
    )
    (folder / 'analysis.json').write_text(json.dumps(result, ensure_ascii=False, separators=(',', ':')))
    write_dashboard(folder, result, e)
    return result


# --- Tabelle per la pagina ----------------------------------------------------

def dashboard_tables(r: dict, e) -> dict:
    """Le stesse cose di analysis.json, in tabelle piatte (una riga = un
    oggetto di celle) più i numeri citati nel testo, già arrotondati come
    vanno mostrati."""
    o, isl, sim = r['overview'], r['island'], r['simulation']
    y26 = [m for m in isl if m['island']]
    count = Counter(m['status'] for m in y26)
    rec_m = r['recording']['monthly']
    small_first = np.mean([m['small'] for m in rec_m[:6]])
    small_last = np.mean([m['small'] for m in rec_m[-6:]])
    yoy = sorted(r['yoy'], key=lambda x: x['delta'] / max(x['y2025'], 1))
    drop = yoy[0]
    fc = r['forecast_no_one_offs']
    i15 = fc['days'].index(15)
    lam = sim['lambdas']
    i15l = lam.index(1.5)
    subs = [x for x in r['recurring'] if x['kind'] in ('abbonamento', 'bolletta') and not x['stopped']]
    gaps26 = [m['gap_allowed'] for m in y26]
    facts = dict(
        spese=o['expenses'], primo=o['first'], ultimo=o['last'], mesi=o['months'],
        media_mese=round(o['monthly_avg']), scontrini_pct=round(o['scanned_share'] * 100),
        al_giorno=o['per_day'], esercenti=o['merchants'],
        sabato_pct=round(r['week']['saturday_share'] * 100),
        isola_mesi=len(y26), isola_piante=count['planted'], isola_straordinarie=count['one_off'],
        isola_sopra=count['over'], isola_poco=count['not_recorded'],
        isola_senza_straordinarie=count['planted'] + count['one_off'], premio_soglia=rules_reward(12),
        annuali_totale=round(r['annual']['total']), annuali_mese=round(r['annual']['per_month']),
        ricorrenti_mese=round(sum(x['monthly_cost'] for x in subs)), ricorrenti_n=len(subs),
        aumenti=sum(len(x['changes']) for x in r['recurring']),
        mancanti=sum(len(x['missing']) for x in r['recurring'] if not x['stopped']),
        prev_lineare_15=round(fc['linear'][i15]), prev_profilo_15=round(fc['profile'][i15]),
        prev_meglio_pct=round((1 - fc['profile'][i15] / fc['linear'][i15]) * 100), prev_mesi=fc['months'],
        proiezione=round(r['projection']['projected']), proiezione_bassa=round(r['projection']['low']),
        proiezione_alta=round(r['projection']['high']), speso_finora=round(r['projection']['spent']),
        oggi_giorno=r['projection']['day'], limite=round(r['projection']['limit']),
        cat_nuovi=r['categorizer']['first_time'], cat_nuovi_ok_pct=round(r['categorizer']['first_time_ok'] * 100),
        cat_ripetuti_ok_pct=round(r['categorizer']['repeat_ok'] * 100), cat_casi=len(r['categorizer']['cases']),
        viaggio_min5_pct=round(sim['year_any']['viaggio']['min5'][i15l] * 100),
        viaggio_min8_pct=round(sim['year_any']['viaggio']['min8'][i15l] * 100),
        irregolare_min5_pct=round(sim['year_any']['irregolare']['min5'][i15l] * 100),
        irregolare_min8_pct=round(sim['year_any']['irregolare']['min8'][i15l] * 100),
        poisson_min5_pct=round(sim['year_any']['poisson']['min5'][i15l] * 100),
        sim_utenti=sim['users'], buco_min=round(min(gaps26), 1), buco_max=round(max(gaps26), 1),
        stesso_giorno_pct=round(r['recording']['lag']['same_day'] * 100),
        domenica_pct=round(r['recording']['lag']['sunday'] * 100),
        dopo_pct=round(r['recording']['lag']['later'] * 100),
        piccole_prima=round(small_first, 1), piccole_dopo=round(small_last, 1),
        piccole_calo_pct=round((1 - small_last / small_first) * 100),
        calo_categoria=drop['cat'], calo_pct=round(-drop['delta'] / drop['y2025'] * 100),
    )
    wd = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom']
    hits = []
    for x in r['recurring']:
        for d, a in zip(x['dates'], x['amounts']):
            hits.append(dict(merchant=x['merchant'], date=d, eur=a, missing=False))
        for d in x['missing']:
            hits.append(dict(merchant=x['merchant'], date=d, eur=None, missing=True))
    return dict(
        facts=facts,
        calendar=[dict(date=c['d'], eur=c['v']) for c in r['calendar']],
        week=[dict(cat=w['cat'], day=wd[i], eur=v) for w in r['week']['rows'] for i, v in enumerate(w['values'])],
        yoy=r['yoy'],
        pace=[dict(month=int(m), day=i + 1, eur=v) for m, cum in r['pace'].items() for i, v in enumerate(cum)],
        projection=[dict(day=r['projection']['day'] + i, eur=v) for i, v in enumerate(r['projection']['curve'])],
        forecast=[dict(day=d, lineare=r['forecast_no_one_offs']['linear'][i],
                       profilo=r['forecast_no_one_offs']['profile'][i],
                       lineare_tutte=r['forecast']['linear'][i], profilo_tutte=r['forecast']['profile'][i])
                  for i, d in enumerate(r['forecast']['days'])],
        recurring=[dict(merchant=x['merchant'], period=x['period'], kind=x['kind'], count=x['count'],
                        typical=x['typical'], monthly_cost=x['monthly_cost'],
                        changes='; '.join(f"{c['old']:.2f} → {c['new']:.2f} € dal {c['day']}" for c in x['changes']),
                        missing=', '.join(x['missing']), stopped=x['stopped'] or '', news=_news(x))
                   for x in r['recurring']],
        recurring_hits=hits,
        island=[dict(month=m['month'], label=m['label'], status=m['status'], spent=m['spent'], limit=m['limit'],
                     extra=m['extra'], extra_items=', '.join(f"{i['merchant']} {i['eur']:.0f} €"
                                                             for i in m['extra_items']),
                     island=m['island'], gift=m['gift'], records=m['records'], minimum=m['minimum'],
                     gap=m['gap'], gap_allowed=m['gap_allowed'], rate=m['rate']) for m in isl],
        annual=[dict(merchant=a['merchant'], per_year=a['per_year'], yearly=a['yearly'], months=', '.join(a['months']))
                for a in r['annual']['items']],
        merchants=r['merchants'][:40],
        recording=rec_m,
        cases=[dict(c, cause=_cause(c), proposal=PROPOSALS.get(c['merchant'], '')) for c in r['categorizer']['cases']],
        simulation=[dict(scenario=k, rule=g, rate=lam[i], year_any=v[i], month_denied=sim['month_denied'][k][g][i])
                    for k, rules_ in sim['year_any'].items() for g, v in rules_.items() for i in range(len(lam))],
        gap_curve=sim['gap_curve'],
    )


def _month_of(day: str) -> str:
    d = dt.date.fromisoformat(day)
    return mlabel(d.year * 100 + d.month)


def _news(x: dict) -> str:
    """Cosa è cambiato in una spesa ricorrente, in poche parole."""
    out = [f"aumento {c['old']:.2f} → {c['new']:.2f} € da {_month_of(c['day'])}".replace('.', ',')
           for c in x['changes']]
    if x['stopped']:
        out.append(f"interrotta dopo {_month_of(x['stopped'])}")
    missing = [_month_of(m) for m in x['missing']]
    if missing:
        out.append('manca ' + ', '.join(missing))
    return '; '.join(out)


def _cause(c: dict) -> str:
    if c['source'] == 'none':
        return 'nessuna parola chiave'
    if c['source'] == 'keyword':
        return f"«{c['matched'].lower()}» porta a {c['suggested']}"
    return f"somiglia a «{c['matched'].title()}», già imparato"


# Cosa cambierei nelle parole chiave o nelle regole del suggerimento.
PROPOSALS = {
    'Barbiere Salvo': '«barbiere», «parrucchiere» (ora non ci sono)',
    'Lavanderia Bolle': '«lavanderia»',
    'Mercato di Piazza Carlo Alberto': '«mercato» in Spesa',
    'Poste Italiane': '«poste»',
    'Eni Plenitude Gas': 'pareggio eni/gas: a parità vince la parola più lunga; «plenitude» in Casa',
    'Bella Napoli': 'confrontare gli esercenti imparati anche quando il nome è contenuto, non solo all\'inizio',
    'Regalo compleanno': '«regalo» in Altro',
    'Assicurazione RC auto': '«assicurazione», «rc auto»',
    'OVS': '«ovs», «coin», «primark»',
    'Studio Dentistico Greco': '«dentist» invece di «dentista»: copre anche «dentistico»',
    'Bollo auto ACI': '«bollo», «aci»',
    'Officina Pappalardo': '«officina», «gommista», «meccanico»',
    'Ticketone': '«ticketone» in Svago e, a parità, vince la parola più lunga',
    'PlayStation Store': 'pareggio store/playstation: a parità vince la parola più lunga',
    'Lido Azzurro': 'somiglianza per inizio troppo larga: chiedere più lettere in comune',
    'Bottega Artigiana': 'niente da fare: si sceglie a mano',
    'Enilive Station': '«enilive», il nuovo nome dei distributori Eni',
}


def rules_reward(slots: int) -> int:
    return slots // 2 + 1  # rewardThreshold in lib/island/rules.dart


def write_dashboard(folder: Path, r: dict, e) -> None:
    (folder / 'dashboard.json').write_text(json.dumps(dashboard_tables(r, e), ensure_ascii=False,
                                                      separators=(',', ':')))
    slim = e[['id', 'date', 'merchant', 'category_id', 'account_id', 'amount_cents', 'scanned', 'created_at']].copy()
    slim['date'] = slim['date'].dt.strftime('%Y-%m-%d')
    slim['created_at'] = slim['created_at'].dt.strftime('%Y-%m-%dT%H:%M:%S')
    slim.to_csv(folder / 'expenses_slim.csv', index=False)


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[2] == '--forecast':
        # Solo il modello della previsione dell'app, senza riscrivere i file.
        for row in past_months_model(load(Path(sys.argv[1]))[0]):
            print(f"storia {row['history']:2} mesi, {row['months']:2} mesi di prova: errore {row['error']} €, "
                  f"nella fascia {row['inside']:.0%}, larga {row['width']} €")
        sys.exit()
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    r = main(Path(sys.argv[1]))
    o = r['overview']
    print(f"{o['expenses']} spese, {o['months']} mesi chiusi, media {o['monthly_avg']} €/mese, "
          f"scontrini {o['scanned_share']:.0%}, {o['per_day']} registrazioni/giorno")
