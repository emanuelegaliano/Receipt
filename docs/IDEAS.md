# Ideas and to-dos

By importance, from 1 to 10. The letter is the size, where it is known: S
hours, M days, L a week or more.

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
  mid-range phone. The bottom bar has three tabs: Riepilogo, Andamento and
  Categorie.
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
