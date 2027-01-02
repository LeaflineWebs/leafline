# Leafline Lead Finder - installer project (v9)

Electron window + the same Python engine as before (Google Maps scraping, SQLite, owner lookup).
Your existing data in `~\LeaflineLeadFinder` is picked up automatically.

## Folder layout matters
Open a terminal INSIDE the `leafline-app` folder (the one that contains `main.js` and `package.json` with the name `leafline-lead-finder`).
Do not run `npm init` or `npm install <something>` in a parent folder: that creates a second, wrong `package.json` and `package-lock.json`
(name `leafline-installer-project`, main `index.js`) and `npm start` then fails. If you have those, delete them.
For GitHub, upload the CONTENTS of `leafline-app` so that `.github/workflows/build.yml` and `package.json` sit at the top level of the repo.

## Easiest way: let GitHub build both installers (no tools needed on your PC)
1. Create a GitHub repo (private is fine) and upload everything in this folder, including the hidden `.github` folder.
2. Open the repo > Actions > "Build installers" > Run workflow.
3. In about 10 minutes download from the run's Artifacts:
   - `windows-exe`  -> Leafline-Lead-Finder-Setup-10.1.0.exe
   - `mac-dmg-apple-silicon` / `mac-dmg-intel` -> the .dmg for M1-M4 Macs / older Intel Macs

## Build it yourself
- Windows: install Python 3.10+ (tick "Add to PATH") and Node.js LTS once, then double-click `build_windows.bat`. It builds `dist\Leafline-Lead-Finder-Setup-10.1.0.exe` and opens that folder. Run that .exe to install the app (Start Menu + desktop shortcut, opens in its own window, not a browser).
- Mac (must be run on a Mac): `./build_mac.sh`. DMG lands in `dist/`.
- A DMG cannot be built on Windows, and an .exe is best built on Windows, so the GitHub route is simplest.

## Try it without installing
Double-click `run_dev.bat` (Mac/Linux: `./run_dev.sh`). It installs what is missing, then opens the app.

## If the build says "spawn EPERM"
Windows or your antivirus blocked the installer tool. build_windows.bat now copies the project to %LOCALAPPDATA%\LeaflineBuild (outside Downloads) and, if still blocked, asks Windows (one UAC prompt) to exclude only that folder from Defender. With a third-party antivirus, add that folder as an exclusion yourself.

## If it doesn't open
The app writes everything the engine prints to `engine.log`:
Windows `%APPDATA%\\Leafline Lead Finder\\engine.log`, Mac `~/Library/Application Support/Leafline Lead Finder/engine.log`. Send me that file.

## Notes
- Needs Microsoft Edge or Google Chrome installed on the computer (the scraper opens it, as before).
- The installers are unsigned. Windows SmartScreen: "More info" > "Run anyway". Mac: right-click the app > Open the first time.
  Removing those warnings needs paid code-signing certificates (Windows) / an Apple Developer account (Mac).
- Settings like colors live in the `:root` block of `UI_HTML` inside `backend/leafline_backend.py`.


## Shared team database (v10)
See `SETUP_SUPABASE.md`. Employees sign in with their own account; all leads, deals and calendar events sync through Supabase. Tests: `python tests/test_sync.py`, `tests/test_ui.py`, `tests/test_import.py` (run against a built-in fake server, no internet needed).

## What is new in 13.0: one place for the money
- **Money replaces Profits** (needs the 22nd database update; until then the old page stays). One ledger holds every
  payment, cost, repayment and refund, and the dashboard, calendar, leaderboard and client pages all read it.
  Code: backend/leafline_finance_ui.py. Totals are worked out in `finCalc()`.
- **Received means received.** Owed, possible and future money are separate figures. CAD and USD are never added.
- **Repeating charges** are switched on and off by hand. Bills are written when due and count only once received.
- **Company card and calculator:** what is left to repay = original funds - bank now - repayments not yet in the bank.
- Tests: tests/pg/test_finance_sql.mjs (rules) and tests/test_finance.py (the app).

## What is new in 10.1
- **Notes & Scripts** (sidebar): private notes, notes shared with the team, and a Google-Docs-style script editor (bold, italic, underline, strikethrough, colours, highlight, font and size, headings, bullets, numbering, alignment, links, undo/redo, paste with formatting). Everything saves by itself.
- **Script panel**: press the page icon at the top (or Ctrl+J) to keep a script open beside your phone numbers on Find Leads, Called Leads or the Calendar. Drag its edge to resize, A- / A+ for text size, search inside it.
- **Call Log**: every call, by every employee, with filters (employee, date, outcome, business/phone) and a "Log a call" button for the seven outcomes.
- **Admin** (James, Omar, Akbar only): daily targets, roles, activate/deactivate, everyone's numbers, export of company data.
- **Calendar**: Month / Week / Day views, event types (meeting, follow-up, scheduled call, task) and tick-off for tasks.
- `ADMIN_TOOLS.bat`: add an employee, reset a password, reactivate, back up (needs `tools\.env`, admin computer only).
- Tests: `python tests/test_features.py` and `tests/test_ui_features.py` as well as the three older ones.

Optional: run `supabase/migrations/20261106000002_tasks.sql` once in the Supabase SQL editor to switch on "tasks done" on the Team page. The app works without it.

## 10.1 additions
- **Profile pictures:** Account > Upload photo (JPG/PNG/WebP, any size; it is cropped square and shrunk). Everyone sees everyone's picture on the Team page. To share them, run `supabase/migrations/20261106000003_avatars.sql` once in the Supabase SQL editor; until then a picture only shows on your own computer.
- **Meetings from Called Leads:** every "Meeting set up" card has an *Add to calendar* button (or shows its date), and the column has an *Add* button to schedule any called business, with one-click times (today, tomorrow, in 2 days, next week).
- The script button now sits right next to the notification bell.


## v10.2: website, phone app, automatic updates, richer profiles
See **WEBSITE_AND_UPDATES.md**. The website is generated from the same interface file as the desktop app (`python tools/build_web.py` writes the `docs/` folder) and talks straight to Supabase through `web_src/engine.js`. Desktop updates use electron-updater with GitHub Releases (`updater.js`, `github_workflows/release.yml`).

## What is new in 11.3
- **Confirm payment** (Profits page and Calendar): a deal payment only counts toward money made (Profits, Dashboard, leaderboard) after someone presses **Confirm** once the money is really in. Payments whose date passed without a confirmation are listed under **Waiting for confirmation**. Run `supabase/migrations/20261108000007_confirm_payments.sql` once (it is also in `RUN_IN_SUPABASE.sql`) so confirmations are shared with the team.
- **Call Log animations**: rows cascade in, new calls glow when they arrive, counts tick up, filters and chips respond to touch.
- **Called Leads groups fold away**: click a group header (for example "Home renovation" under Meeting set up) to hide it; it stays hidden until you open it again. The arrow next to each column's count folds or opens every group in that column.
- **Phone layout pass**: every text box is 16px so iPhones no longer zoom in, bigger tap targets, call-log filters in two columns, the Settings save row and data-folder path no longer run off the screen, the lead pop-up gives the owner box a full row and the results a 2 x 2 grid, the Team page's Online label no longer sits in a stray box, and the calendar header and More menu fit on 320px phones.
- Browser tests can run on Windows: set `LEAFLINE_CHROME` to Chrome or Edge (for example `C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe`). New test: `python tests/test_payments.py`.

## What is new in 11.4: Messages
Team chat inside Leafline (sidebar > **Messages**, also on phones and the website):
- Direct messages with anyone on the team, and group chats (name, description, picture, add/remove people, leave).
- @mentions with a picker (stored as real references, so renaming someone never breaks them), and @everyone for
  group owners/admins. Mentions get highlighted, counted, notified and listed under the **Mentions** tab.
- Reactions, replies (click the preview to jump to the original), edit, delete, pinned messages, formatting
  (**bold**, *italic*, ~~strike~~, `code`, lists, links), a searchable emoji picker with recently used emoji.
- Files and screenshots: drag and drop, paste, or the + button; upload progress, picture previews, downloads.
- Read receipts, typing indicators, online status, unread and mention badges, a notifications list, mute,
  pin and archive per chat, search across chats, people and messages.
- Live: new messages arrive within about a second (Supabase Realtime), with automatic fallback to checking every
  few seconds. Messages written without a connection wait on the device and send themselves once it is back.
- **Setup:** run `supabase/migrations/20261108000008_messaging.sql` once (it is also in `RUN_IN_SUPABASE.sql`).
  Details in SETUP_SUPABASE.md.
- **Tests:** `cd tests/pg && npm install` once, then `node test_messaging_sql.mjs` (security rules on a real
  Postgres) and `python tests/test_messages.py` (three people chatting at once in the app and on the website).

## What is new in 11.5: call streaks
- A streak grows by one for every workday someone makes at least **25 calls**. Weekends never break it, and 25 calls on a
  weekend counts as a bonus day. Today never breaks it either: until midnight the streak still counts from yesterday.
  Missing a workday, even by one call, starts it over. (The 25 is `STREAK_GOAL` in backend/leafline_backend.py.)
- Colours: 3 days yellow (Spark), 5 orange, 10 dark orange, 15 red, 20 dark red, 30 purple, 45 dark purple, 60 blue.
- Every card on the Team page shows that person's streak under their latest activity: a gradient bar with the milestones
  (reached ones lit, the next one dashed, the rest grey), today's progress out of 25 and their best streak.
- The flame badge also shows next to names on Team cards, profile hover cards (including in Messages), profile pop-ups
  and the Messages details panel. No database update needed.

## What is new in 12.0.1: data diet (the database stopping for everyone) and phone fixes

- **Why it stopped**: Supabase locked the project for `exceed_egress_quota` (free plan download allowance used up).
  Every open copy re-downloaded all profile pictures and banners every minute, the Team page reloaded every 8 s,
  the PC app polled every 4 s all day and night, and every id of every table was re-downloaded every minute.
- **Now**: pictures via fingerprints (database update 20) or every 30 min; own full profile every 30 min; deletion
  check every 15 min; website syncs every 10 s in use / 30 s idle; PC app 10 s in use / 90 s when hidden or idle
  (the page tells it); Team page 45 s; banners 30 min; leaderboard off-page 10 min; posts 2 min.
- **While locked** (HTTP 402): both apps say "paused" in plain words, keep changes on the device and upload them later.
- **Phones**: full business names in Find Leads, Clients clears the bottom bar, Pipeline stage row fits, bigger "See all".
- Tests: `tests/test_egress.py` (counts real requests), `tests/pg/test_avatar_sig_sql.mjs`.

## What is new in 12.0: clients, and a tidier app

- **Clients** (sidebar > Clients & money): every business you work for with contact details, status, priority, tags,
  team (with responsibilities), notes, services, money and a timeline. Search, filters (status, payments, services,
  teammate, tag) and sorting; cards on phones.
- **No duplicate money**: a client's services are its deals and its payments are their confirmed payments. "Set up
  from deals" turns existing deals into clients in one step without changing them.
- **Connected**: dashboard card (needs attention, overdue, quick actions), client chips on Profits, Pipeline "Won" ->
  add client, invoices prefilled from the client, invoices made from a deal now link to that deal.
- **Navigation**: grouped sidebar and phone More menu; no duplicate floating bar on computers.
- **Layout fixes**: Pipeline fits on computers (stage buttons on phones), Called Leads filters fit on phones,
  Invoices tabs fit on phones, summaries in one row on laptops, More menu closes when you tap the page you're on.
- **Database update 19** (`supabase/migrations/20261118000019_clients.sql`, included in `RUN_IN_SUPABASE.sql`):
  additive only, RLS on, writes through checked functions. Tests: `tests/pg/test_clients_sql.mjs`, `tests/test_clients.py`.

## What is new in 11.22.1: reminders button fixed

- Reminder notifications now appear just under the top bar instead of on top of the bell, reminders, account and sign-out buttons, which made the reminders button impossible to click.
- No notification pops up over the reminders list while it's open.
- Several due at once show the newest (two on a computer, one on a phone) plus a "+ more due · See all" button.
- Phones: notification buttons fit on one row; the empty list message reads properly.

## What is new in 11.22: emails found on business websites
- `enrich()` / `find_email()` in `backend/leafline_backend.py`: the same homepage + contact/about pages the PC app already
  reads for owner names now also give the business's email (mailto links, text, Cloudflare `data-cfemail`, "name [at]
  shop [dot] com"). Own-domain addresses win; images, placeholders, no-reply, builder and tracking addresses are skipped.
- Saved in the existing `leads.email` column (no database update needed), synced both ways; a known email is never
  replaced by "N/A" from a computer that hasn't seen it yet (`merge3`). Editable in Find Leads and Called Leads, saved
  from the email pop-up's To box, used to fill the To box, and exported in CSV.
- The website's own Google searches can't read other websites from a browser, so emails come from PC searches (and typing).

## What is new in 11.20: AI email writer
- `backend/leafline_email_ui.py` (added to the shared page like the other modules): a "Write email" pop-up for one
  business. Type a quick request or tap a quick pick, choose Friendly / Professional / Short, and it writes a subject and
  a full email using the business's name, kind, reviews, website (or lack of one), contact name and call notes. Your
  signature is added at the bottom (editable, remembered). Send with your email app (mailto), Gmail, or Copy.
  - Find Leads: **Email** in a business's details. Called Leads: **Write email** in the pop-up.
  - After a call (No answer / Interested / Meeting, or a logged call) a small card offers to write it, after any
    reminder or meeting pop-up; from there it writes straight away from the call result and notes.
  - Not set up yet, or offline: a plain template is filled in and the pop-up says so.
- `supabase/functions/email-draft/index.ts`: the Supabase Edge Function that writes it: Groq's free plan when `GROQ_API_KEY`
  is set (Llama 3.3 70B, then 3.1 8B), otherwise Claude (`claude-opus-4-8`, structured output: subject + body) with
  `ANTHROPIC_API_KEY`. The keys are Supabase secrets only. Each request is checked with the person's own
  sign-in through `email_quota_take()` (active teammates only, 150 a day).
- 18th database update (`supabase/migrations/20261117000018_email_drafts.sql`): `email_drafts`, `email_quota_take`.
  Setup: SETUP_SUPABASE.md > "Eighteenth migration + Email writer".
- Tests: `tests/test_email.py` (website PC + phone, PC app), `tests/fn/test_email_draft.mjs` (the function, in Node),
  `tests/pg/test_email_sql.mjs` (database rules).

## What is new in 11.19: pipeline, follow-ups and smarter calling
- `backend/leafline_productivity_ui.py` (added to the shared page like the other modules):
  - **Pipeline** page (sidebar and More): Called > Interested > Meeting > Proposal sent > Won > Lost. Stages come from
    the call result (a closed deal with the same name = Won); drag a card or use **Move to** to place it by hand
    (shared). No change for 7 days = **Stale**. Everyone / Mine / Stale only.
  - **Automatic follow-ups** (Settings > Calling, on by default): No answer = reminder next workday at a different
    time of day; Voicemail (Call Log) = 3 workdays later; Interested opens the reminder pop-up. One per business.
  - **Call warnings**: a flag in the list, a note in the details, and a question before calling a business a
    teammate called in the last 14 days or one that said "not interested".
  - **Lead scores**: Find Leads > Sort > Best prospects (no website, few reviews, good rating, owner/email known).
    It doesn't look at how old a website is.
  - **Saved searches**: save the area + business type; one click runs it again (only new businesses are added); due
    again every 7 days, with a reminder when the app opens.
  - **System health** (Admin): which database updates have been run, and each person's app version and sync.
- 17th database update (`supabase/migrations/20261116000017_pipeline_health.sql`): `lead_stages`, `lead_guard`,
  `app_status`, `team_health`.
- Tests: `tests/test_productivity.py` (website PC + phone, and the PC app) and `tests/pg/test_pipeline_health_sql.mjs`.

## What is new in 11.18: profit splits
- `backend/leafline_splits_ui.py` (added to the shared page like the other modules): pressing **Confirm** on a payment
  (Profits or Calendar) opens a pop-up to confirm it and choose who gets credit, by percent. A confirmed payment shows
  its split as a chip; click it to change it. The deal pop-up has **Profit split** for the deal's default.
- 16th database update (`supabase/migrations/20261113000016_deal_splits.sql`): table `deal_splits` (read by everyone
  signed in) and `deal_split_set` (admin or the deal's credited person; percents add up to exactly 100; active
  teammates only). Activity shows who split what (percents, never amounts).
- The leaderboard (money), Revenue Champion and Deal Closer count each person's share. A payment's own split wins,
  then the deal's default, then 100% for the person the deal is credited to.
- Tests: `tests/test_splits.py` (PC app + website, PC and phone sizes) and `tests/pg/test_splits_sql.mjs` (the real
  rules on a real Postgres).

## What is new in 11.17: liquid glass
- `backend/leafline_glass_ui.py` (added to the shared page like Messages, Invoices and Reminders): an optional look,
  switched on and off in **Settings > Appearance > Liquid glass**. Off by default; the choice is saved on the device
  and follows the account like the theme. No database update needed.
- Real optics, not a blurred card: each glass surface gets its own SVG filter. A normal map is drawn on an offscreen
  canvas at the surface's exact size and corner radius, and `feDisplacementMap` bends what is behind it only in the
  outer 12-24px rim, in three colour channels at slightly different strengths for a thin prism fringe. The middle of
  the map is flat (128,128,0) so text never moves. Interior frosting is done inside the same filter, masked to the
  middle, so the bent rim stays sharp. Specular rim light, plus a highlight that follows the pointer.
- Presets: frosted-pill (top bar buttons, search, bottom bar, theme button), thick-lens (dialogs, pop-ups, hover cards,
  notifications), liquid-mercury (switch thumbs, on a spring: stiffness 280, damping 22), subtle-pane (sidebar, cards,
  dashboard tiles).
- Budget: maps are made only when a ResizeObserver reports a size, shared by same-size surfaces, never while
  scrolling or moving the mouse. Nothing bigger than 900 x 900 bends; at most 14 cards bend at once (6 on phones).
- Chromium only for the bending (the desktop app, Chrome, Edge). Safari and Firefox get clean frosted glass
  (`blur(16px) saturate(180%)`). The tint comes from the theme's colours, so it works with every theme.
- Tests: `tests/test_glass.py` (every theme, PC and phone sizes; stripes behind each surface prove the rim bends and
  the middle does not).

## What is new in 11.16: call reminders
- `backend/leafline_reminders_ui.py` (added to the shared page like Messages and Invoices): **Set reminder** in the Find
  Leads detail panel and in the Called Leads business pop-up. It saves a private reminder (15th database update) with a
  copy of the company details, the owner's name and the call notes. Quick times: in 1 hour, in 3 hours, tomorrow 9 am,
  in 3 days, next week.
- Clock button in the top bar (next to the script button, on phones too): due now / later today / coming up / done.
- When the app opens: a "Today's reminders" pop-up (after the meetings/payments pop-up, never on top of it).
- While the app is open: a notification in the top right when a reminder comes due (Open, Call, Done, Snooze 10 min),
  plus a system notification if the window is hidden and notifications are allowed. Each reminder notifies once.
- Fixed: in Find Leads, saving the owner (when you moved to the notes box) redrew the panel and wiped the notes being typed.
- Tests: `tests/pg/test_reminders_sql.mjs` (real Postgres) and `tests/test_reminders.py` (website PC + phone, PC app).

## What is new in 11.15: invoices, team cards, Kyle and Mubaraq
- **Invoices page** (sidebar and phone menu). `backend/leafline_invoices_ui.py` holds its styles, page code and the PDF
  maker; it is added to the shared page like Messages, so the PC app and the website match.
  - List with tabs (All, Drafts, Unpaid, Overdue, Paid, Void), totals (invoiced, outstanding, overdue, paid), search,
    client filter and date range. Editor with client suggestions (past invoices, deals, leads), items with quantity,
    price and per-item tax, percent or dollar discount, tax rate, currency, payment terms, notes and terms.
  - Save as draft or issue; edit, duplicate, delete drafts, email the client (mailto draft), Download PDF. Admins: mark
    paid (amount, date, method, reference, note), undo payment, void (with a reason), restore, save as template.
  - Templates (admin): reusable items, payment terms, notes and terms; archived, never deleted.
  - Settings (admin): company details, tax name / rate / number, e-Transfer email and recipient name, extra payment
    instructions, number prefix (LF-2026-0001), days to pay, currency, footer.
  - PDF: written directly (real text, Helvetica, vector logo, page numbers), not a screenshot. The e-Transfer email is a
    mailto link, and an "Email us when you've paid" button opens the client's email app addressed to the e-Transfer
    email with the invoice number filled in. It can't send the e-Transfer: that's done in the client's bank app.
    Desktop: Save dialog (`save-pdf` in main.js / preload.js). Website: download (phones: share sheet when available).
  - Profits: a deal's pop-up has **Create invoice** (client and payments filled in).
- **Team cards**: the profile card shows department, responsibilities, skills, work contact, account status and the
  join date; anything marked `data-au` anywhere in the app opens it (Team, Leaderboard, Admin, comments, invoices...).
  Edit your own from the card or Settings > Team card details; admins can edit anyone's. Cards and banners are
  preloaded in the background (refreshed every 5 minutes) so the card opens instantly.
- **Kyle and Mubaraq**: `tools/seed_users.py starters` / ADMIN_TOOLS option 6, regular employees (see SETUP_SUPABASE.md).
- Needs the 14th database update (`RUN_IN_SUPABASE.sql`). Until it is run, Invoices says so and profiles open without the
  extra details. Tests: `tests/pg/test_invoices_sql.mjs` (real Postgres) and `tests/test_invoices.py` (website on PC and
  phone sizes + the PC app, with the invoice functions on real Postgres).

## What is new in 11.14: Mac app updates itself
- `release.yml` has a `mac` job after the Windows job, for Apple Silicon (macos-15) and Intel (macos-15-intel), both for
  macOS 11+ (python.org Python, MACOSX_DEPLOYMENT_TARGET 11.0, Playwright pinned to 1.56.0 on Mac because newer ones ship a Node that needs macOS 13.5, and a check that no file inside needs a newer macOS). It builds the `.dmg` and `.zip`, gives the
  app an ad-hoc signature (`tools/mac_adhoc_sign.js`, electron-builder afterPack), checks the update list matches the
  zip, tests the real swap script (`mac_update.js`) on the Mac runner, then uploads the files to the same release.
- `updater.js` on a Mac: no electron-updater (it needs a paid Apple certificate). It reads its update list and downloads
  the `.zip` for its own chip (`latest-mac-arm64.yml` / `latest-mac-x64.yml`), verifies the SHA-512 and, on restart, runs `mac_update.js` to swap the app (rolling back on failure).
  Same launch-time flow, loop guard and Settings button as Windows.

## What is new in 11.13: confirm meetings and payments
- **Confirm meeting**: after a meeting's time, its card in Called Leads (Meeting set up) shows "Confirm meeting"; once
  confirmed it shows "Met". Also in the business pop-up under the meeting time, with Undo.
- **On app open**, a window asks about your own meetings from the last 30 days that passed unconfirmed ("It happened" or
  pick a new time) and, for admins, payments whose date passed unconfirmed ("Received" or "Change dates", which opens
  the deal). "Remind me later" closes it until the next start.
- Needs the 13th database update (RUN_IN_SUPABASE.sql). Until it is run, payments still work and meetings say so.

## What is new in 11.12.1: banner uploads fixed
- Uploading a big banner could fail with "You're offline". Supabase cuts the connection when a file is over its
  upload limit (8 MB until the 10th database update is run; at most 50 MB on the Free plan), and the app reported
  every dropped connection as offline. Now still banners are shrunk to 3000px wide before uploading (usually well
  under 1 MB), animated ones are kept as they are, and a file the server refuses is reported as too big, not offline.
- The banner preview no longer refuses files over 20 MB.

## What is new in 11.12: filter your leads
- **Find Leads > Filter**: country, state/province, city and business type. Matches the start of words ("kitch" finds
  Kitchener), knows province/state short forms (ON = Ontario, NY = New York), takes several values with commas, and
  shows the business types in the chosen area as tap-to-add buttons with counts. It looks through all saved searches,
  stays on (per person) until cleared, and Select all only ticks what it shows. Built for phones and PCs.
- **Scrollbars** restyled everywhere: thin, rounded, theme-coloured, no arrow buttons.
- **Mac**: the desktop app no longer waits for a Mac update that is never published (only the Windows installer is
  built online); Check for updates says so and points to the website. Pop-up background blur now also works on older
  iPhones (Safari prefix).
- No database update needed.

## What is new in 11.11: find new leads on your phone
- **Find Leads on phones** has a "Find new leads" button: area + business type, press Search, and new businesses are
  added for the whole team (one per phone number; businesses someone already called are left out).
- **Google Places** does the phone search once an admin pastes a Google key in Settings > Finding leads on phones.
  Leafline counts every request and stops at the monthly limit (default 900, under Google's 1,000 free a month).
  Set a daily quota in Google Cloud too; the in-app guide shows how.
- **No key, or the limit used up?** The search is sent to your Leafline app on your PC, which runs the normal Google
  Maps search and sends the leads back. Your PC needs Leafline open and signed in as you. Stop works from the phone.
- **Thought of the day disappears after 24 hours** (it was 36). Posting the same thought again shows it again.
- Needs the 12th database update (RUN_IN_SUPABASE.sql). Until it is run, phones say so when you search.

## What is new in 11.10: company costs
- **Admins can record company costs** on the Profits page (Add cost): what it was, the amount, the date, and whose
  money it comes off (yourself by default). Everyone sees the list; only admins see Add and Remove, and the database
  refuses anyone else.
- Costs are **taken off the money made** that month (Profits "Made in ...", Dashboard) and **off that person's money
  on the leaderboard** (which can go below zero, shown as -$).
- Needs the 11th database update (RUN_IN_SUPABASE.sql). Until it is run, admins see a note and nothing changes.

## What is new in 11.9: banners, picture shapes, What's new
- **Banners up to 100 MB** (profile pictures stay at 8 MB). Needs the 10th database update (RUN_IN_SUPABASE.sql).
  Supabase also caps uploads project-wide: 50 MB on the Free plan (Storage > Settings), so banners over 50 MB need a
  paid plan with that limit raised.
- **Fixed: profile picture squashed into an oval** on shorter screens. The sidebar shrank its contents to fit; now
  pictures, logos and round buttons keep their exact shape at every size, the sidebar tightens up on short windows
  (and scrolls if needed), and the top bar fits on narrow windows.
- **What's new window:** after each update, a short list of what changed appears once (all missed updates if you
  skipped some). Reopen it any time from Settings > App & updates. Add each release's notes at the top of
  PATCH_NOTES in backend/leafline_backend.py when you bump the version.

## What is new in 11.8.3: phone fixes
- **Fix: the Find Leads list could be invisible on phones.** With hundreds of leads the list is very tall, and the
  fade-in only started once 4% of it was on screen, which a phone can never show. Long panels now appear as soon
  as a piece of them is visible.
- The lead generation note is hidden on phones, and the selection bar no longer peeks out under the page bar.
- **Called Leads on phones:** the drag tip and Export are hidden, the filters sit in one swipeable row, and the four
  counts are tabs: tap Meeting set up / Interested / No answer / Not interested to see that list full width.
- Phones say **News** instead of Announcements (More menu and page title).

## What is new in 11.8.2: Find Leads on phones
- **Call works on the website.** 11.8.1 copied the number instead of calling when Leafline was opened in Safari on
  an iPhone. Now any phone offers to call, on the website too; computers still copy.
- **Find Leads scrolls like a normal page.** The list used to sit in a small box with its own scroll (about two
  leads visible). Now the whole page scrolls and you see five or more leads at once. On phones the desktop-only
  search note and Export CSV are hidden to save room.
- **A Call button on every lead.** Tap it and your phone offers to call. When you come back to Leafline after the
  call, that business opens at "Mark this business as", so logging the result is one more tap.
- **Mark several at once:** tick businesses and a bar shows "N selected · Mark as…".
- **The bottom bar sits on the bottom edge** of the screen, full width, with room for the iPhone home bar.
- **More menu:** long names like Announcements no longer get cut off.
- **Messages:** the chat scrolls up and down only; it can no longer be dragged sideways.

## What is new in 11.8.1: calling from your phone
- **Find Leads works on phones.** Tap a business and its details slide up full-screen: phone, hours, owner, notes,
  Website and the result buttons (Meeting set up, Interested, No answer, Not interested). Back (or swiping back on
  iPhone) returns to the list; marking a result does too.
- **Tap to call.** Phone numbers are call links, and there is a big **Call** button in the business details and in
  the Called Leads window. On an iPhone or Android phone, tapping it offers to call the number. On a computer (and
  in the desktop app) the same tap copies the number instead.

## What is new in 11.8: dashboard, profiles and speed
- **Dashboard banner:** the small pictures are gone. It keeps your greeting and the Find new leads / Start calling
  button, and adds your call streak and an **Up next** list: your businesses waiting for a call back (interested first,
  then no answer, longest-waiting first). Tap one to open it, or the phone button to call / copy the number.
  The Made in ... box is wider.
- **Email and phone now save everywhere.** They used to be kept only on the device where you typed them, so the
  website, the desktop app and other computers each looked empty. Needs the 9th database update (RUN_IN_SUPABASE.sql).
  Either Save button on Settings now saves both cards.
- **Crop your profile picture** when you add it: drag to move, zoom with the slider, mouse wheel or a pinch.
- **Notes and scripts:** a Dark page / Light page switch (like dark mode in Google Docs), and reactions on notes and
  scripts shared with the whole team (9th database update).
- **Faster chats:** the chat list and recent messages show at once from a copy on your device while news loads;
  chat pictures keep their links for 3 hours so they come from the browser's cache; off-screen pictures wait until
  you scroll to them; profile pictures are no longer copied into every message, card and row.
- **Fixes:** leaderboard positions read 1, 2, 3... instead of everyone on the same total showing "#2"; the theme
  buttons are centred; Team cards no longer cut off "Online/Offline" or long bios; the call notes box has room to
  write; the chat box no longer draws a second outline; a little more glow around the app.

## What is new in 11.7: polish pass
- The Leafline logo now sits in the top-left corner for everyone (sidebar on computers, top bar on phones). Your own
  picture stays where your account lives: under the logo in the sidebar, and at the right end of the phone's top bar.
  The start-up animation now flies the logo to its home in the corner.
- Fixed a stray letter (your initial) that showed next to the page title on computers. A style name used by Messages
  clashed with the phone's picture button.
- On mid-size screens (about 860 to 1365 pixels wide) the floating page bar no longer runs under the sidebar and off
  the window. It keeps the main shortcuts there, and the sidebar still lists every page.
- Motion: Team, Leaderboard, Announcements, Messages, Profits, Notes and Admin now ease their content in when you open
  them, like Dashboard and Called Leads already did. Pages that wait for the database show a shimmering outline of
  what is coming instead of "Loading...". Switching chats slides the conversation in. Counters and badges pop in.
  The activity list cascades open. Sign-in errors nudge so you notice them. The theme list fades out when closed.
- "Reduce motion" in Windows, macOS, iPhone or Android settings is now respected everywhere, including the page title.
- The desktop app no longer asks for two font files it never had (two failed requests every launch) and has its own
  tab icon.

## What is new in 11.6: more themes
- Eight new themes next to Forest, Emerald and Midnight (which look exactly as before): Ruby (red), Amber (orange),
  Gold (yellow), Lime (green), Ocean (blue), Indigo, Violet, and Obsidian, a darker near-black theme with the Leafline green.
- Settings > Appearance shows a little preview of every theme. The sidebar, top bar and the phone's More menu have a theme
  button that opens the full list. Your choice still follows you to every device.
- Buttons, highlights, glows, charts, progress bars, your chat bubbles, the logo and the dashboard picture follow the theme.
  Colours that mean something (meeting set up, open now, payment received, online) stay the same in every theme.
