# Changelog

What changes in Receipt, one section per published version.

## 0.6.2

### Fixed
- The + menu opens and closes smoothly, the first time too. Its circles, labels and x were seven glasses, each
  blurring the screen behind it again on every frame; now the page behind the menu is photographed and blurred once,
  when it opens, and the pieces sit on it as veils. The whole page behind the menu looks frosted.

## 0.6.1

### Fixed
- Scrolling and animations are smooth again. In 0.6.0 the glass of the bars and of the + reworked the whole screen
  on every frame to make the colours behind it livelier; now each glass does it only where it is, and looks the same.

## 0.6.0

### New
- A new look, with bars that float above the pages:
  - The bottom bar is a capsule away from the screen edges, with the + in a round button next to it. When you
    switch tab, the highlight slides to the new one like a drop.
  - The + opens a menu of its own: the three choices (photograph a receipt, choose from gallery, enter manually) pop
    up above it and the + turns into an x. Back, the x or a tap outside closes it.
  - The bottom bar, the + and its menu and the windows that open from the bottom are made of glass: the page shows
    through, blurred, bent at the edges and a little more colourful. The icons at the top are glass over the
    painting and solid on the other pages. With high contrast on, everything is solid.
  - Large titles, with the icons at the top in a floating capsule. The content scrolls under the bars and fades out.
    Pages opened on top (Transactions, Settings, the expense form, the scan, the island) have back in a floating
    circle.

### Changed
- Grey backgrounds. The colour you choose in the settings stays on what should stand out (the +, the chosen tab,
  buttons, switches, the selected month), while backgrounds, cards and bars are true greys, nearly white in light
  mode and nearly black in dark mode.
- Rounder cards without a border. Categories, each day of Transactions and each Settings section are grouped in one
  card.
- The windows that open from the bottom are detached from the screen edges and rounded on all corners, above the
  keyboard when it is open. Text fields are filled and rounded.
- Messages at the bottom appear above the bar, and the empty-month hint points to the +.

## 0.5.0

### New
- Recurring expenses. "Repeat" in the expense form makes an expense come back every day, week or month, or every N
  days, weeks, months or years. Receipt adds each copy on its day, like the latest one in the series, and tells you
  what it added. A new frequency applies from the next copy, "Doesn't repeat" stops it, and deleting one asks
  whether to delete the next ones too.
- The Trends tab, between Summary and Categories:
  - At this pace: where the month will probably end, worked out from the months you have already recorded, with the
    range it will most likely fall in and a chart of the month next to the previous one. It needs one full month of
    expenses and gets better with each month, up to a year. It counts the recurring expenses still to come and the
    big expenses you had in the same month last year.
  - To stay within your limits: for each category with a limit, what you have left against what you usually spend
    from today to the end of the month.
  - When you spend: what you spend on average on each day of the week, over the last 12 weeks.
- Shop names. When you correct a name read from a receipt (say "CDS" to "Famila"), Receipt remembers it for the next
  receipts from that shop. Names that differ only by "S.r.l.", "unipersonale" and the like are one shop, and the
  suggestions show each shop once.

### Changed
- In the summary, tapping a category opens its expenses of the month. Transactions left the bottom bar: all expenses
  open from "See all" under the recent ones.
- The island allows a week away: at least 8 days in a row without expenses are always fine (before, if you recorded a
  lot, as few as 5). Months not yet planted are checked again with the new rule.
- Better category suggestions: new words for mechanics, tyres, car tax and insurance, Plenitude, TicketOne, OVS,
  markets, barbers, hairdressers, laundries and the post office. On a tie the more specific word wins: "PlayStation
  Store" is Leisure, not Shopping. Your starting categories get the new words too, and keep yours.
- The app is lighter: about 70 MB instead of 124 MB.
- A backup made with 0.5.0 can't be restored on 0.4.x.

## 0.4.1

### New
- Receipt is now free software under the GNU GPL v3: anyone can use, study and change it, and whoever redistributes
  it has to keep the same licence, credit the author and share the source code. Settings → Updates → Licence shows
  the notice and opens the licence, together with those of the third-party software inside the app (RapidOCR and its
  PP-OCRv4 models, Clipper, ONNX Runtime, SQLite3MultipleCiphers and the Dart packages).

## 0.4.0

### New
- The island. Every month you close within your limits, you can plant something on this year's island: you choose
  the plant (trees, fruit trees, palms, shrubs, flowers and succulents, 32 in all) and where it goes. Every year
  starts a new island; the old ones stay, and the arrows above the island take you back to them.
  - "Within your limits" means the total of the categories that have a limit, so one category over can be made up
    by the others. A limit changed after the 5th counts for the island from the next month, and Receipt tells you
    when you change one.
  - The month also has to be recorded as usual, never with more than 10 days in a row without expenses: otherwise
    not recording would look like saving.
  - If more than half of the island is planted by the end of the year, something appears in the middle.
  - The island follows the seasons (snow in winter, flowers in spring, fallen leaves in autumn), and with the dark
    theme you see it at night, with the moon in the phase of that day.
  - The first time, last month's plant is a gift (except in January). If you already have expenses this year, those
    months count too.
- The app colour and the colour of each category can now be any colour, picked from a colour wheel with a brightness
  slider, besides the ones already there.

### Changed
- Export data now includes the island. A backup made with 0.4.0 can't be restored on 0.3.x.

## 0.3.5

### New
- Your expenses and receipt photos are now encrypted on the phone. Someone who copies the app's files (for example
  from a rooted phone) sees only unreadable data; it opens only with your password or your fingerprint.
  - The database is encrypted with SQLite3MultipleCiphers, each photo with AES-256-GCM, using a random key. That key
    is kept in the Android Keystore, locked by your password; the password itself is not stored anywhere.
  - The fingerprint opens the same key through a Keystore key that Android unlocks only after a recognised
    fingerprint. If you add or remove a fingerprint on the phone, Receipt asks for the password once and offers to
    turn the fingerprint on again.
- The update dialog shows a few lines on what's new before downloading (from the next update on: 0.3.4 cannot show
  them).

### Changed
- After updating, the first unlock must be with the password, not the fingerprint: it is needed to encrypt the data
  you already have. If the fingerprint was on, Receipt then asks you to confirm it once.
- Export data asks for the password (not the fingerprint) before creating the zip. The zip itself is still not
  encrypted, so it can be opened anywhere and restored on another phone; photos in it are plain JPEGs.
- Android's automatic backup is off for Receipt: the encrypted data could not be opened on another phone anyway. Use
  Export data.

### Fixed
- Plain copies of photos and backups no longer stay in the app's cache: the copies made by the photo picker, the
  share sheet and the file picker, and earlier exports, are deleted.

## 0.3.4

### Fixed
- Turning the painting of the day off and on again no longer downloads it again: the image stays on the phone while
  the painting is off, and the same day it comes back straight away. On another day the old painting is shown until
  the new one has arrived, then the old image is removed.

## 0.3.3

### Fixed
- A backup that had been unzipped and zipped again (for example after WhatsApp or Telegram, or on a computer) was
  refused with "This zip is not a Receipt backup" because its files were inside a folder. Receipt now looks inside
  the folder, and ignores the extra files added by macOS (`__MACOSX`, `.DS_Store`) and Windows-style paths.
- When a zip is refused, the message now names the file, what is missing and what the zip contains.
- Restoring a backup made before 0.3.2 no longer turns the painting of the day off for good: Receipt asks again at
  the next launch.

## 0.3.2

### New
- Painting of the day, if you want it: a public-domain painting from The Metropolitan Museum of Art as the background
  of Summary, Transactions and Categories, a different one every day out of 600 vertical works. Receipt asks at first
  launch (and once after updating); you can change it in Settings → Appearance.
  - One image a day (about 0.7 MB) is downloaded from Wikimedia Commons; none of your data is sent. If the internet is
    not available, yesterday's painting stays.
  - The "i" at the top opens the painting: the whole image (tap to zoom), author, date, medium, dimensions, the
    introduction of its Wikipedia article where there is one, and links to The Met, Wikipedia and Commons.
  - A slider sets how visible the painting is (5–50%, 20% by default), with a preview.
  - The password and fingerprint screen stays plain.

### Changed
- The internet is now used for the update check and for the painting of the day, each only if you allow it.

## 0.3.1

### New
- Automatic updates, if you want them: at first launch Receipt asks whether it may check online for new versions.
  When one is out, a banner tells you; the app downloads it, checks its SHA-256 and opens the Android installer.
  You can change your mind in Settings → Updates.
- Jump to any month: tap the month name in Transactions or Summary to pick month and year.
- 36 more icons for categories.

### Fixed
- The app could close by itself after scanning many receipts in a row: it now uses about a third of the memory
  (ONNX Runtime without the CPU arena, smaller previews, image cache capped at 32 MB).
- If Android closes Receipt while the camera is open, the photo is no longer lost: it is read when the app restarts.

### Changed
- The app now has the INTERNET and REQUEST_INSTALL_PACKAGES permissions, used only for the optional update check
  and to install updates. No data is collected.

## 0.1.0

First release: receipts read on the phone, card and cash expenses, categories that learn, monthly limits, lock with
password and fingerprint, backup to a .zip, English and Italian.
