# Ideas and to-dos

By importance, from 1 to 10. The letter is the size, where it is known: S
hours, M days, L a week or more.

- **[9 · S] Island: tolerate at least 8 days without records, not 5**
  (`minGap` in `lib/island/rules.dart`, its tests and the table in
  `docs/ISLAND.md`). With the current rule someone who records 1.5 expenses a
  day and is away for a week without recording loses that month's plant in 85%
  of simulated years; with 8 days, 13%. Today the more you record, the fewer
  days you can skip: from 1.2 records a day the rule does not tolerate even a
  week. Simulation in `tools/analyze_spending.py` (`simulate_rule`). Already
  agreed.
- **[7 · S] Tapping a category in the summary shows only its movements**.
  `ExpensesScreen` can already filter by category (`_categoryFilter` in
  `lib/ui/expenses_screen.dart`): a tap on a row of the categories card opens
  the month's movements with that filter on. The other way, filtering the
  "Ultimi movimenti" card in place, changes something that is often below the
  bottom of the screen.
- **[7 · S] The APK is about 120 MB**. The release is already built for arm64
  only (`--target-platform android-arm64` in `.github/workflows/release.yml`),
  but that applies to Flutter's libraries, not to ONNX Runtime: v0.4.1 still
  carries it for x86_64 (35 MB) and armeabi-v7a (20 MB), which no phone
  running the app uses. `abiFilters` = `arm64-v8a` on the release build type
  (`android/app/build.gradle.kts`) should bring it to about 70 MB. The in-app
  update downloads the whole APK every time.
- **[7 · S] Category suggestion: missing keywords and a tie-break**
  (`defaultCategories` in `lib/data/database.dart`, `suggestCategory` in
  `lib/receipt/categorizer.dart`). New keywords: «officina», «gommista»,
  «meccanico», «bollo», «aci», «assicurazione», «rc auto» (Trasporti);
  «plenitude» (Casa e bollette); «ticketone» (Svago); «mercato» (Spesa); «ovs»
  (Shopping); «enilive» (Trasporti); «barbiere», «parrucchiere»,
  «lavanderia», «poste», «regalo» (Altro); «dentist» instead of «dentista»,
  so that «dentistico» matches too. On equal points the category with the
  longest matching keyword wins, not the first one: today "PlayStation Store"
  goes to Shopping («store») and "Ticketone" to Salute («ticket»). New
  keywords reach existing users only with a migration that adds them to the
  default categories; the tie-break reaches everyone with the update. Already
  agreed.
- **[7 · M] Recurring payments**: expenses that repeat (rent, subscriptions,
  bills), added automatically every month or week.
- **[6 · L] A more modern UI, with glass in Apple's style**. Cards, the bottom
  bar and the sheets as frosted glass over the daily painting, which already
  sits behind the three main screens (`ArtBackground` in
  `lib/art/art_ui.dart`). Flutter 3.47 does this on its own: `BackdropFilter`
  with a blur, a translucent fill and a thin light edge; with many cards on
  screen, `BackdropGroup` and `BackdropFilter.grouped`, which blur the
  background once for all of them (one package measured 14 ms a frame without
  grouping and 4.5 ms with it, on an Android phone at 90 Hz). The "liquid"
  glass of iOS 26, which bends the light at the edges, needs fragment shaders
  on Impeller and exists only in young packages (liquid_glass_easy,
  liquid_glass_plus, g1455): to try on one element, such as the bottom bar,
  not on the whole app. First a prototype of the summary screen, to check how
  text reads over a blurred painting, what glass looks like with the painting
  turned off (on a flat background it is only grey), and the speed on a real
  mid-range phone.
  - **The bottom bar without "Movimenti"**: the list opens only from "Vedi
    tutti" in "Ultimi movimenti" (today `onSeeAll` in `lib/ui/home_shell.dart`
    switches tab; it would open a page). The bar is left with two tabs,
    Riepilogo and Categorie: keep it or move Categorie elsewhere. Can go out
    before the rest of the refactor.
- **[5 · M] "At this pace" in the monthly summary**: where the month will
  probably end for the categories with a limit, with a band, next to the sum of
  the limits. See [the model in detail](#at-this-pace-the-month-end-forecast)
  below. Needs at least 2 closed months, and the model checked on real data
  first ([Before building it](#before-building-it)).
- **[4 · L] Rewind (year in review)**: a recap at the end of the year, in the
  style of Spotify Wrapped, computed on the phone: months within the limits,
  the category where spending dropped the most compared with the previous
  year, the most frequent shop, the biggest expense, how many receipts were
  scanned, and at the end the year's island with the reward at its centre.
  Shareable as an image, without amounts. Comes after the island. The app has
  existed since November 2026, so the first full year to recap is 2027.
- **[4 · S] "Salute" (health) has a default red that can be confused with
  "over limit"**. A new default reaches only new installs; existing users
  change it with the colour wheel.
- **[4 · L] Reading card payment notifications** (after the first version).
  Needs notification access, which lets the app read every notification, and
  a parser for each bank's wording. Already agreed.
- **[2 · L] Encrypted automatic backup to Google Drive** (password,
  app-private folder). Not a priority for now. Today the only copy outside the
  phone is the manual export, which is not encrypted (`lib/data/backup.dart`).
- **[2] On the 1-core emulator a scan takes over a minute** (about 3 s on a
  real phone). It only slows down testing.

## "At this pace": the month-end forecast

### What it shows

In the summary of the current month, under the total, one line for the
categories that have a limit (the same ones the island counts), for example on
9 November:

> At this pace about 680 € at the end of the month. Limits: 840 €.

The band is drawn next to it. Shown from the 5th of the month: before that
there is too little of the month to go on.

### The model

- `S`: spent so far this month in the categories with a limit, today included.
- `L`: days left in the month after today.
- Forecast: `S + a + b × L`.

`a` and `b` come from the last 12 closed months. Each day `d` of each of those
months is one point: `x` = days left after `d`, `y` = what was still spent from
`d + 1` to the end of the month (month total minus spent up to `d`). Twelve
months give about 360 points.

The line is fitted with median regression (least absolute deviations), not
least squares. A 438 € insurance or a 560 € hotel pulls a least-squares line
up; the median line hardly moves. So the app does not need to know which
expenses are one-offs. On the synthetic user it gives `a` = −24 € and `b` =
24.4 € per day left, the same line that least squares gives once the one-offs
are removed by hand.

On the phone: iteratively reweighted least squares. Each round solves a 2×2
weighted least-squares system in which every point weighs 1/|residual| (with
at least 1 €); 50 rounds on 360 points take no time.

Example, 9 November 2026: `S` = 194 €, `L` = 21, forecast 194 − 24 + 24.4 × 21
≈ 682 €.

### The band

Residuals (`y − a − b × x`) of the points whose days left are within 2 of `L`;
their 5th and 95th percentiles are added to the forecast. On the synthetic
user the real total fell inside the band 82% of the time (72% with the 10th
and 90th percentiles). It is 417 € wide on average: wide at the start of the
month and mostly upwards, because past months had one-off expenses
(410-1,150 € on 9 November), narrow towards the end.

### History

- The current month never enters the fit.
- Only full months count: from the month after the first record.
- At least 2 closed months, otherwise no forecast.
- 12 months work better than 6: 118 € of error at mid-month instead of 135 €.
- One-off expenses already paid are in `S`; future ones cannot be predicted
  and are most of the error.

### Accuracy

Mean error on the month's real total (one-off expenses included), synthetic
user, 16 months from September 2025 to October 2026:

| Day of the month | 5 | 10 | 15 | 20 | 25 |
|---|---|---|---|---|---|
| This model | 194 € | 172 € | 118 € | 83 € | 39 € |
| Spent + median remainder of the last 6 months | 269 € | 228 € | 131 € | 84 € | 42 € |
| Linear pace (spent ÷ days gone × days in the month) | 281 € | 208 € | 191 € | 160 € | 64 € |

Without one-off expenses this model misses by 82 € at mid-month.

### Tried and dropped

Measured with one-off expenses left out, error at mid-month, against 86 € for
the same days-left line fitted with least squares on all the history:

- More variables (Saturdays left, spent so far, average of the last three
  months): 91-95 €. Their coefficients come out near zero or only add noise.
- A straight line through the current month's own days: 112 € (184 € on the
  10th).
- The month total regressed on spent so far, one regression per day: 84 €
  with all the history, 103 € with six months.

### Before building it

The synthetic data has the habits chosen for it (groceries on Saturday, rent
on the 2nd). `days_left_model` in `tools/analyze_spending.py` measures the
error and the band; repeat it on real data, with the tables of a backup's
`receipt.sqlite` exported to the same CSVs.
