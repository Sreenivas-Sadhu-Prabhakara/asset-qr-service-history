# Asset QR Service History

Stick a QR tag on every AC, pump and panel you maintain. Scan it on the next visit and the
app shows the model, the serial, the install date, the warranty position **with the figures
it was worked out from**, what is still open from last time, and every visit anybody has
written up — so the second technician does not re-diagnose from scratch.

The sticker is on a unit in a lobby where anyone can photograph it, so **the QR code carries
an opaque tag and nothing else**. The record lives in the app.

Explainer site: **[docs/index.html](docs/index.html)** ·
part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/).

## What it does

- **Registers an asset and issues it an opaque tag.** Ten random characters from a 32-letter
  alphabet with `I`, `L`, `O` and `U` left out, so a tag read off a scratched sticker is not
  misread into another one.
- **Prints a sticker sheet.** One self-contained HTML page, inline SVG QR codes, A4 print
  rules, no barcode package and no network access of any kind.
- **Looks up a scan.** Paste the scanned code or type the tag. A tag this register has never
  seen is a **loud miss**, and nothing is created.
- **Shows the service history**, with every visit's fault, work, parts, who paid, and what
  was left open.
- **Keeps "nothing recorded" apart from "nothing found".** Every observation is `NOT
  RECORDED`, `stated as none` (with what was checked and what it showed), or recorded — and
  says which in those words.
- **Works out a warranty position from terms you entered**, and prints the term, the start
  date, the last day of cover and the paperwork it came from as the basis for the answer.
- **Is append-only with a real `sha256` chain.** No edit, no delete, no back-dating. A
  correction is a new entry naming the one it replaces; both stay.
- **Exports** a CSV of the register, a full JSON backup, and a plain-text service history for
  the customer that carries the register's entry count and head hash.
- **Fetches nothing, ever.** No server, no account, no sync, no analytics, no font download,
  no barcode service, no map.

## Who it's for

AMC and service firms in India and the Philippines managing installed equipment on other
people's sites: air conditioning, pumps, panels, lifts, compressors, DG sets. The technician
is in a plant room with no signal, holding a phone, and needs to know what this unit has
already done before they open it.

## The rules it implements

The catalog entry this tool was built from records **no statute**. There is no prescribed
form, rate, threshold or deadline here, and none has been invented. What there is instead is
the body of practice that makes a maintenance record usable in a warranty claim or a dispute,
implemented literally:

| Rule | How it is implemented | Where you see it |
| --- | --- | --- |
| A tag on a public surface must not be a record | The QR payload is `AQS1:` plus a ten-character random tag. Nothing else is encoded, ever | The sticker, and `test/privacy_test.dart` |
| Silence is not a clean bill | `Recorded.notRecorded` / `statedNone` / `recorded` on every observation, printed in words | Every visit, app and receipt |
| An empty history is a prompt, not reassurance | `NO SERVICE HISTORY RECORDED` as a severe finding, with the sentence that it is not a record of no faults | Asset screen, receipt |
| A record of evidence is not edited | Append-only: no update and no delete path exists for a written entry | Correction flow |
| A correction must name what it replaces | A superseding entry with a reason; both stay visible | Correction flow |
| A record cannot be back-dated | The recording time is read from the device clock inside the write path; no draft has a field for one | Every entry |
| A visit cannot be about a day that has not happened | A service date later than the device's today is refused | On writing |
| A late write-up must declare itself | `daysLate` from the calendar day of the recording time; `WRITTEN UP n DAY(S) AFTER THE VISIT` | Every late visit |
| Alteration of a written record must be detectable | `sha256` chain over a version-tagged canonical form; verify names the breaking entry | Settings, receipt |
| A verdict must show its rule | Every warranty verdict prints the term, start, basis, source and the date compared against | Asset screen, receipt |
| No warranty data may be invented | Terms are operator-entered per asset; absent terms read `NO WARRANTY RECORDED`, never "expired" | Asset screen, receipt |
| An unsourced figure is marked unverified where it is read | `UNVERIFIED:` caveat in the app when nobody named the paperwork | Warranty card |
| Derived, never stored | The standing details, the standing visits and the open issues are all replayed from the entries | Everywhere |

No section number, form number, rate or deadline is cited anywhere in this tool, because none
applies to it.

## Install and run

Flutter 3.44 or newer with Dart 3.12. The repository builds for the web as it stands;
`flutter create --platforms=android,ios .` adds the phone targets.

```sh
git clone https://github.com/sreenivas-sadhu-prabhakara/asset-qr-service-history.git
cd asset-qr-service-history

flutter pub get
flutter run -d chrome          # or a connected phone

flutter test                   # 162 tests
flutter analyze
dart format --output=none --set-exit-if-changed .

flutter build web --release
```

## The sticker carries the key, never the record

This is a deliberate privacy decision, not a technical limitation.

A sticker on an air conditioner in a lobby, a pump in a car park or a panel in a stairwell is
**physically visible to everybody in the building**. Whatever the QR code encodes, assume a
stranger has read it. So it encodes exactly this:

```
AQS1:7K2M9XQ4PT
```

A scheme prefix and an opaque tag. **No model, no make, no serial number, no customer name,
no site address, no install date, no warranty, no fault history, and no URL** that would hand
any of those to a web server. The tag comes from `Random.secure()`: it is not derived from
the asset, the customer or even the time of registration, so two stickers cannot tell a
stranger which unit went in first.

`test/privacy_test.dart` takes a fully-populated asset and a fully-populated visit, breaks
every field into words, and asserts that not one of them appears in the payload, on the
printed sticker sheet, or in any export filename.

**The trade, stated plainly:** the sticker is useless to anybody without the register —
including to you, if you lose the phone and have not taken a backup. The only thing printed
beside the tag is your firm's name, if you set one, so a customer knows whose tag it is.

## "No service history recorded" is not "this asset has had no faults"

On a repeat visit that distinction is the whole point, so it is in the model, in the words and
in the colour of the text:

> **NO SERVICE HISTORY RECORDED.** This is NOT a record that this asset has had no faults. It
> means nobody has logged a visit against this tag in this app. The unit may have a history
> with the customer, with the manufacturer, or with whoever held the contract before. Ask
> before you treat it as healthy.

The same rule runs through every field. A fault is `NOT RECORDED` (printed with "this is not a
record that there was none"), `no fault found` — which the app will not accept without what was
checked and what it showed — or the fault itself. Work done is the same three ways. A count of
recorded faults is never shown without the history state beside it. A scan of an unknown tag is
a miss and creates nothing.

## Warranty: your figures, our arithmetic, the basis every time

This app ships **no warranty data** and knows no manufacturer's terms. Terms vary by make, by
model, by component and by the invoice a unit was sold under, and a confident wrong answer
costs a service firm a rejected claim or a customer an argument.

So the length, the start date, what that date is, where the figures came from and what the
warranty covers are all entered per asset by somebody who read the paperwork. The app does the
date arithmetic — in whole months, clamped to the end of a short month, so 31 January plus one
month is 28 February — and prints the basis beside the answer.

Where nobody entered terms, the app says **NO WARRANTY RECORDED** and adds that this is *not*
a record that the warranty has lapsed. Where terms exist with no stated source, the verdict
carries an **UNVERIFIED** caveat in the app itself. Where nobody said what the warranty
covers, the verdict says that "within the term" means only that the date falls inside it, not
that this fault is covered. A visit logged as "claimed under warranty" that the recorded terms
do not support is flagged on that visit, with the date the term ended.

## Offline is the normal case

The technician is in a plant room with no signal. The app makes **no network calls at all**,
and nothing in it is ever shown as synced, queued or waiting to upload, because nothing is.

The consequences are stated rather than hidden: the register is on **one device**; two people
cannot keep it at once; registers cannot be merged; there is **no automatic backup**, so if
the phone is lost the register goes with it; and the recording time is only as right as the
device's clock, because there is no time server behind it.

## The QR encoder, and what has not been demonstrated

`lib/domain/qr.dart` is a QR Code (ISO/IEC 18004) encoder in pure Dart: byte mode,
error-correction level M, versions 1 to 40, with the data mask chosen by the standard's own
penalty rules. There is no barcode package. It is a Dart port of the encoder two sibling tools
in this catalog ship in Go.

`test/qr_test.dart` checks its tables against **published reference data**: the Reed-Solomon
codewords for `HELLO WORLD` at 1-M, the Annex C format words for level M, the Annex D version
word, the alignment-pattern positions and the level-M data-capacity table, plus the finder,
timing and dark modules of a rendered symbol.

**What has not been demonstrated: scanner compatibility.** No physical sticker has been
printed and scanned by this project, and no third-party decoder was available on the machine
this was built on to read back a rendered code. The encoder matches the standard's reference
data; whether a given phone reads a given sticker at a given print size depends on the printer
and the lens. **Print one sheet and try it before you print a hundred.**

The app also does **not open the camera**. Your phone's own camera app already reads QR codes:
point it at the sticker, it shows `AQS1:...`, and you paste or type that in. A camera decoder
would mean another plugin, and on the web it fetches its decoder from a CDN — which would
break the one promise this app makes.

## Where the register is stored, and who can read it

One JSON document under the key `assetqr.register.v1`, in this device's own app storage:

| Platform | Where |
| --- | --- |
| Android | the app's private `shared_prefs` XML, under the app's own user id in `/data/data/dev.openmsme.assetqr/` |
| iOS | `NSUserDefaults` inside the app's own container |
| Web | `localStorage` for the origin the app is served from, inside the browser profile |

**Who can read it:** anyone who can unlock this device and open this app can read all of it —
every customer name, every site address, every fault — and so can anyone holding a full backup
of the device. On a rooted or jailbroken device, any process running as root. Nobody else:
there is no account, no server, no sync and no analytics.

**Identifiers never reach a filename.** Exports are `assetqr-register.csv`,
`assetqr-backup.json`, `assetqr-receipt.txt` and `assetqr-stickers.html` — fixed names, so no
tag, customer, site or date travels through a file picker, a chat preview or a backup index.

## How the code is laid out

```
lib/
  domain/   pure Dart: every rule and the QR encoder, no Flutter imports, unit-tested
  data/     the local store, the write path, the share wrapper
  ui/       screens and widgets
test/       162 tests: the chain, the encoder, the privacy promise, the write gate, widgets
docs/       the explainer site published with GitHub Pages
```

A test enforces that `lib/domain/` imports no Flutter, no storage and no plugins, so every
rule runs and is tested without a device.

| File | What it owns |
| --- | --- |
| `domain/dates.dart` | `ServiceDate` — a calendar day with no time, a different type from a clock instant, plus month arithmetic that clamps |
| `domain/qr.dart` | The QR Code encoder and its SVG output |
| `domain/asset.dart` | The entry, the three-state `Recorded`, the identity, the visit, the warranty terms, the drafts (which cannot carry a recording time), the tag alphabet |
| `domain/register.dart` | The register, the canonical form, `hashForEntry`, `verifyRegisterChain` |
| `domain/history.dart` | The replay: standing details, standing visits, open issues, and every finding in the words a customer reads |
| `domain/warranty.dart` | The verdict, its basis and its caveats |
| `domain/tag.dart` | What goes in the QR code, and the printable sticker sheet |
| `domain/export.dart` | CSV, the JSON backup, and the customer receipt |
| `data/asset_store.dart` | The only door into the register: reads the clock, refuses, appends, hashes |

## The hash chain, honestly

Each entry stores the `sha256` of the entry before it and the `sha256` of its own canonical
form — a length-prefixed, escaped, **version-tagged** (`assetqr-entry-v1`) rendering of every
field, both dates and the warranty figures included. Each entry is always re-hashed under the
version it was written with, so adding a field in a later release will not make chains written
before it verify as broken. An entry under a version this build does not know is reported as
**unverifiable**, never as intact.

`verifyRegisterChain` re-walks the whole chain and names the first entry that fails, and says
whether it failed because its contents changed after it was written or because an entry was
removed, inserted or moved. The tests prove it by mutating a *serialised* entry and reading it
back — including the realistic attack of changing a visit and recomputing its own hash, which
then breaks at the entry after it.

**What it does not catch:**

- **Truncation.** Deleting entries from the *end* leaves a chain that verifies perfectly,
  because nothing inside the register records how long it should be. The defence lives outside
  it: the customer receipt carries the entry count and head hash at the moment it was
  produced. Once the customer holds those, a shorter register is visibly a different register.
- **Authorship.** There is no key and no signature. Anyone with the app and the device could
  build a fresh register with a consistent chain. What they cannot do is quietly change one
  visit the customer already holds a hash of.
- **Truth.** An intact chain over a service record that lies is an intact chain over a lie. It
  protects the record, not the facts.

## Dependencies, and why each one is here

| Dependency | Why |
| --- | --- |
| `flutter` | The SDK. |
| `crypto` | `sha256` for the chain. Pure Dart, so the chain is tested without a device. |
| `shared_preferences` | The smallest well-known local store that works on every platform this builds for. One JSON document; a database engine would be more moving parts for no gain. |
| `share_plus` | Opens the system share sheet so you pass a sticker sheet or a backup to *your own* apps. The app deliberately has no way to send anything itself. |
| `flutter_lints` | Lint rules, development only. |

No barcode, state-management, HTTP, date, i18n, PDF or analytics package. The QR encoder is in
this repository. State is one `ChangeNotifier` behind an `InheritedNotifier`. The
`cupertino_icons` package a new Flutter project ships with was removed.

**The font is bundled, not downloaded, and the interface is ASCII.** Flutter's web engine
resolves its default text style by the family name `Roboto` and fetches that font from
`fonts.gstatic.com` when no family of that name is registered — bundling the same file under
another name does not stop it. `fonts/` holds the SDK's own Roboto with its licence,
registered in `pubspec.yaml` **as `Roboto`**. And because a sibling tool in this catalog
measured in a real browser that the em dash, the middle dot and the curly apostrophe each
triggered a per-character Noto fallback download *even though the bundled font declares them*,
the whole interface is written in ASCII and a test pins the allow-list of non-ASCII characters
at empty. `web/flutter_bootstrap.js` points the rendering engine at this app's own copy,
because Flutter's default fetches several megabytes of CanvasKit from Google's CDN.

**The browser check that proves it.** The release web build and the explainer page were each
served from a local static server and loaded in headless Chromium (Playwright), with every
network request and console message recorded, and the app driven through registering an asset
and viewing its QR code. Result: **app 10 requests, 0 to any other origin, 0 console errors;
explainer page 5 requests, 0 to any other origin, 0 console errors.** The engine came from
`/canvaskit/` and all three Roboto weights from `/assets/fonts/` — nothing from
`fonts.gstatic.com`, and no Noto fallback was requested.

## Where this sits among the other tools

This tool owns **the asset record and its service history**, and deliberately does not
duplicate its neighbours:

- [AMC Renewal Revenue Engine](https://sreenivas-sadhu-prabhakara.github.io/amc-renewal-revenue-engine/)
  — contracts, the visit cadence they generate, renewal nudges.
- [Service-Van Parts Inventory](https://sreenivas-sadhu-prabhakara.github.io/service-van-parts-inventory/)
  — van stock, consumption per job, reorder levels. This tool records the parts a technician
  says went in, in their own words, and keeps no stock level.
- [Inspection Checklist App](https://sreenivas-sadhu-prabhakara.github.io/inspection-checklist-app/)
  — checklist templates and a per-site inspection with pass/fail/NA and photo evidence.

## Scope and accuracy — what it does NOT do

- **It is not an inspection, a certificate, a warranty determination or a decision on any
  claim**, and it does not make anyone compliant with anything. It records what a technician
  says they found and did. Whether a warranty claim succeeds is a matter for the
  manufacturer's terms and the people deciding it.
- **It ships no warranty data and no equipment taxonomy.** Every warranty figure is one
  somebody entered from paperwork; the asset type is free text. An authoritative-looking wrong
  value is worse than an empty field somebody has to fill.
- **No scanner compatibility has been demonstrated.** See the encoder section above.
- **It does not open the camera.** Scan with your phone's camera app and paste the code.
- **No cloud, no sync, no backup, no multi-user.** One register on one device.
- **No photographs.** Inspection evidence is a different tool's job; a photo roll would also
  be the one thing in this app that could carry a customer's site into a backup.
- **No money.** Who pays is recorded as a basis, not an amount; billing is the AMC tool's job.
- **The findings are completeness checks, not an audit.** Passing them means the form was
  filled in, not that the asset is healthy or that the figures are right.
- **The hash chain cannot detect entries deleted from the end**, proves nothing about who
  wrote the record, and proves nothing about whether it is true.
- **English-only interface**, deliberately ASCII.

MIT licensed. Part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/).
