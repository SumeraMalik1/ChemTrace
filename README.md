# ChemTrace

From Sample to Scientific Publication. Samples, results, theses and articles for the research lab.
One Flutter codebase: the Windows app comes first; the Android app follows from the same code.

## What it does

- **Students / scholars** submit samples (each with a short code and description), pick the tests,
  follow each test on its own (with mentor → at laboratory → results), download results,
  keep their thesis and article files with all versions, choose which results go into each,
  set the status, ask for a supervisor review or a plagiarism report, and answer status requests.
- **Mentors** can also submit their own samples and start their own articles, like scholars; any
  mentor can send those samples on. Mentors send tests to laboratories (one at a time or all at once), upload the results the lab
  emails back, replace a wrong file, attach plagiarism reports, keep the list of tests and labs,
  and ask scholars for updates on the status board.
- **Admin / Supervisor** sees everything, reviews theses and articles (comments and a marked file),
  invites people and sets roles.
- **IT Support** uses a separate app, **ChemTrace IT**. The everyday **ChemTrace** app has no lab
  setup and no IT console in it at all. In ChemTrace IT press **IT console** at the top, then enter
  the IT code while signed in with the lab IT Google account. 5 wrong codes lock it for 15 minutes;
  it closes after 2 minutes without use. It gives roles to people waiting, renews the lab key,
  changes the IT code, moves storage to a new Drive folder, takes and restores backups,
  shows sync logs, devices and every notification in the lab, puts back replaced result files, and fixes records.

## How the data is stored

Every computer keeps its own copy in a local database, so ChemTrace works offline. That copy and
the cached files are encrypted with a key kept in the system's protected store (Windows Credential
Manager, Android Keystore), so they can only be read through ChemTrace on that device.

Computers keep in step through one folder in the lab's Google Drive (the storage account):

```
ChemTrace Lab Data/
  lab.json        lab details (and where the lab moved, if it did)
  changes/        a small file per sync from each staff device; the newest edit of a row wins
  Backups/        backup-YYYY-MM-DD.json, one a day, the last 30 are kept
  files/          results/, docs/, attachments/, reviews/, plagiarism/
  staff/          lab-key.json, shared only with staff
  people/public/  tests, labs and staff names, shared (read-only) with everyone in the lab
  people/ID/      one student's own data and files, shared only with that student
```

### Who can see what

Everyone signs in with their own Google account, and ChemTrace asks for access to their Google
Drive. Google then decides what each computer can open:

- **Staff** (supervisors, mentors, IT) can read `staff/lab-key.json`, the lab key. Their computers
  use it to see the whole lab.
- **Students** only get `people/public` and their own `people/ID` folder. Their computers never
  hold the lab key, so they can't download other students' samples, results or articles, even
  with technical skills. What a student's computer writes is checked by staff computers: it can
  only change that student's own work (not roles, settings, or other students' data).

**Every file is lab property.** A file a student uploads is offered to the lab storage account
straight away (Google's ownership transfer), and the next staff computer to sync accepts it. From
then on the lab owns it and it uses the lab's storage; the student can open it and upload new
versions but can't delete it. Staff computers also keep a lab-only copy under `files/`. Results,
reviews and reports that staff upload belong to the lab from the start.

Opening a file decrypts it to a hidden temporary copy for Word or the PDF reader; ChemTrace wipes
those copies when it closes and again at the next start.

Staff computers create and share the student folders by themselves when someone is added, and take
access away when someone leaves or changes role. If a student signs in on a staff computer, the lab
key and everyone's data are removed from that computer first.

### Google verification

Full Drive access is a "restricted" scope. Without Google's paid security review, people see
"Google hasn't verified this app" once (press **Advanced › Go to ChemTrace**), and at most 100
people can use it. That is fine for one lab. In the Google Auth Platform, set the audience to
**In production**, otherwise Google signs everyone out after 7 days.

## First run (IT Support)

1. Install **ChemTrace IT** and open it.
2. On the sign-in screen press **Set up a new lab**. It warns first, and refuses on a computer that
   is already in a lab (to start the same lab from empty, use IT console › Delete data › Reset the lab).
3. Sign in with the lab's Google storage account, choose **ChemTrace Lab Data** (new folder),
   keep daily backups on, and choose an IT code of at least 6 digits.
4. Share the **lab code** (IT console › Lab code and key), a short code like `5Ar8-34A8` that works
   until IT changes it. Or add people directly (IT console › Accounts, or the supervisor under Users
   and roles) with their Google email and role.

Everyone else installs **ChemTrace** (not ChemTrace IT) and signs in with their own Google account. Until they are added,
they see an "Almost there" screen where they can type the lab code. That shares a small request
file from their own Drive with the lab storage account; a staff computer checks the code and puts
them under **Waiting for a role**. Google says who owns the file, so nobody can ask in someone
else's name. The screen checks every 2 minutes and opens ChemTrace once they have a role.

Each Google email has one record. If two computers added the same person before syncing (or an
older version did), staff computers merge the records: work moves to one of them, and the role
that was given wins. IT access goes with the IT email, not the role.

### Text formatting

Titles, sample names, notes, status updates and review comments have **x²** and **x₂** buttons.
They use real superscript and subscript characters (CO₂, x²⁺), so they look right everywhere.
Notes, status updates and review comments also have **B**, *I* and U; these are kept as
`**bold**`, `*italic*` and `__underline__` marks.

### Removing someone

IT console › Delete data › People removes a person with their work and every notification about
them; a join request they sent before that is ignored. For a supervisor, mentor or IT person, also
press **Renew lab key** (IT console › Lab code and key): the old key stops working on every
computer, and only staff still in the lab get the new one.

## Building the Windows installer

The build runs only when started by hand.

1. In GitHub open **Settings › Secrets and variables › Actions** and make sure these secrets exist:
   - `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET`: from Google Cloud Console, an OAuth client of type
     **Desktop app**.
   - `LAB_EMAIL`: the lab storage account's Gmail. Join requests made with the lab code go to it.
2. Open **Actions › Build Windows app › Run workflow**, type a version number and press **Run workflow**.
3. When it finishes, open the run and download **ChemTrace-Windows-<version>** under **Artifacts**.
   It holds `ChemTrace-Setup-<version>.exe` for everyone and `ChemTrace-IT-Setup-<version>.exe`
   for IT Support only. They can be installed side by side and share the data on a computer.

In Google Cloud's OAuth consent screen, set the app to **In production**. While it is in Testing,
Google signs everyone out after 7 days.

## Building the Android app

1. Make sure the secrets above exist, plus `ANDROID_KEYSTORE` (the signing key as base64) and
   `ANDROID_KEY_PASSWORD`. Keep a private backup of the key: phones only accept updates signed with it.
2. In Google Cloud Console, add an OAuth client of type **Android** for package `pk.edu.gscwu.chemtrace`
   with the SHA-1 of that key. Google sign-in on phones only works with that key.
3. Open **Actions › Build Android app › Run workflow**, type a version number and press **Run workflow**.
4. Download **ChemTrace-Android-<version>** under **Artifacts**; it holds `ChemTrace-<version>.apk`.

On a phone: the IT console opens by tapping the ChemTrace logo 7 times (on the sign-in screen or the top bar).
It shows people waiting for a role and the join code QR; everything else is in the Windows console.

## For developers

```
flutter pub get
flutter analyze
flutter test
flutter run -d windows --dart-define=GOOGLE_CLIENT_ID=... --dart-define=GOOGLE_CLIENT_SECRET=...
```

Code map: `lib/core` (database, sign-in, app state and actions), `lib/sync` (Google Drive sync),
`lib/ui` (screens). The approved design is the ChemTrace UI/UX design canvas.

Not in this first version: push alerts on phones and desktop (alerts show inside the app for now),
moving storage to another Google account, OneDrive or S3, and backup passwords.
