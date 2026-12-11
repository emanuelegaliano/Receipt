# At this pace

Where the month will probably end, from the months you have already lived. It
needs one closed month and improves as more months go by.

## What it shows

A tab of its own in the bottom bar, "Trends", between Summary and Categories.
The summary stays short; this tab always looks at the current month.

- **At this pace**: about 231 € by month end, for all categories like the
  total in the summary. Under it the month's curve: spent so far, the forecast
  up to the end of the month, last month for comparison and, at the end, the
  band where the total falls eight times out of ten. Touching the curve reads a
  day. Before the first full month it says when the forecast will come.
- **To stay within your limits**: for each category with a limit, what is left
  of the limit against what you usually spend from today to the end of the
  month. The bar is in the app's colour while it fits, red where it goes over;
  the tick marks what is left. The summary already says how much is left; this
  says whether it is enough, given your habits.
- **When you spend**: the average spent on each day of the week over the last
  12 weeks (at least 2), recurring expenses left out.

Code: `lib/data/forecast.dart`, `lib/data/weekdays.dart`, `lib/ui/trends_screen.dart`,
`lib/ui/forecast_ui.dart`, `lib/ui/weekday_card.dart`.

## The model

forecast = spent so far + usual rest + what is already known.

- **Usual rest.** For each past month, what was spent from tomorrow's day to the
  end of that month, without recurring expenses (they come back exactly, see
  below) and without big ones. The median across months, day by day, so the
  curve has the shape of your past months: steps on the days you usually
  spend, flat where you don't.
- **Big expenses** are those from 20% of a typical month up (the median total
  of the past months, recurring left out): 30 € for someone who spends 150 € a
  month, 160 € for 800 €. They would move the median at random.
- **Already known:** the copies of recurring expenses still to come this month,
  expenses entered with a later date, and the big expenses of the same month
  last year after today's day (car insurance, car tax, a summer trip).
- **History:** up to the last 12 closed months. A month counts if the first
  recorded expense is within its first seven days; before that the app was not
  in use yet. The current month never enters, apart from what is already spent.

## The band

The rest of the month is put together 1,000 times, taking for each day left a
past day with the same weekday (big expenses included, since they can always
happen; recurring ones excluded). The band goes from the 10th to the 90th
percentile, always contains the forecast, and is seeded with the date, so it
does not move during the day.

## Accuracy

Synthetic user (`datasets/synthetic_user`), all categories, mean error on the
month's real total and how often the total fell inside the band:

| History | Day 5 | 10 | 15 | 20 | 25 | Inside the band |
|---|---|---|---|---|---|---|
| 1 month | 274 € | 223 € | 200 € | 97 € | 103 € | 70% |
| 3 months | 213 € | 166 € | 134 € | 70 € | 82 € | 83% |
| 12 months | 213 € | 175 € | 119 € | 82 € | 50 € | 86% |

`python3 tools/analyze_spending.py datasets/synthetic_user --forecast` prints
this table.

On the categories with a limit, mean error over days 5 to 25:

| Model | Error |
|---|---|
| Linear pace (spent ÷ days gone × days in the month) | 187 € |
| Median regression on days left (a straight line) | 135 € |
| Median of past months only, or averages by weekday | 137 € |
| This model | 101 € |

The shape of the month alone does not help: with three weeks left there are
about three of each weekday and they even out. The error comes from big
expenses, and many of them come back in the same month every year. The
synthetic user has them in the same month by construction, so 101 € is
optimistic.

On real data (one month of history, 11 December 2026), the linear pace said
346 € for the categories with a limit, this model about 207 €.

## Tried and dropped

- **A straight line** (median regression on days left): a month is made of
  steps, not a line.
- **"Where to save"** (small frequent expenses, subscriptions): it showed small
  expenses, not where to save. The data cannot say what is avoidable; it can
  say where you go over your limits, which is "To stay within your limits".
