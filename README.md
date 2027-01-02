# Polo

An offline file manager and toolbox for Android, made with Flutter by [AlphaOmega Studio](https://github.com/ashwithfrank).

Package: `com.aos.polo` · Version: 1.9.2 · Android only

Polo browses your files and ships with the tools people usually need a separate app for: convert, compress, scan, read text from pictures, work with PDFs, trim and join audio and video, protect PDFs and ZIPs with passwords, and keep private files locked. Everything runs on your phone. There is no internet permission, no account, no ads and no analytics.

## Features

### Browse and organize
- Browse folders with breadcrumbs, list or grid view, sorting, and hidden files (optional)
- A first-run welcome and a "Try a tool" card on Home, so you can look around before giving file access
- Copy, move, rename, delete (with a 30 day Trash), share, create folders, conflict-safe paste
- Hold a file, then slide up or down to select many at once; set the hold time in Settings
- Quick Actions (⋮ menu) on every file, with actions that fit the file type
- Batch rename with live preview, zip and unzip (including password-protected ZIPs, with a prompt to replace or keep existing files), duplicate finder
- Search by name and browse by type (images, videos, audio, documents, archives, apps)
- Favourites (star any file or folder) and Recently opened on Home
- Inspector (details, checksums, metadata) and file compare
- Open with Polo and Share to Polo from other apps (with Save to Downloads for files opened this way), and pick files from Polo for other apps
- Storage screen with an animated gauge that fills as it scans, a breakdown by file type and the largest files
- Viewers for photos, video (continues where you stopped, rotate follows how you hold the phone), music, PDF, text and Markdown (rendered preview, with a source toggle)

### Tools
- **Convert and compress:** images (PNG, JPG, WebP and more) with before/after preview and sharing presets, video compress, photo collage
- **Audio and video:** Convert to (M4A, WAV, FLAC or OGG; MP4 or H.265; sound only), trim, join videos or audio files, video to GIF (up to 10 seconds, with preview)
- **Images:** edit, resize, strip metadata and location, photo info, images to PDF
- **PDF toolkit:** reader with search and night mode, merge, split, compress, organize pages, PDF to images (whole pages, or the pictures inside at their original size), text and Markdown to PDF, watermark, page numbers (with preview), all in any language your phone can show, lock and unlock with a password, scanned PDF to text
- **Scan and create:** QR scanner and generator, text from a picture (OCR, Latin and Devanagari), document scanner
- **Clean up:** large files, duplicates, empty folders
- **Developer and text:** APK analyzer, checksums, encoders and formatters, password generator, text editor, word count, find and replace across files
- **Vault:** password-locked private files (PBKDF2 and AES-256-GCM), with a delay after wrong attempts. A forgotten password cannot be recovered.

Search the tool list by what you want to do, such as "shrink video". Polo asks before stopping a running media job.

OGG and H.265 appear only on phones that support them. A compressed PDF is saved as page pictures, so its text can't be selected or searched.

### Look and feel
- Orange and cream Material 3 design with light, dark and True black themes
- Settings laid out in labelled panels with rocker switches
- Short messages drop in from the top, so they never cover the action buttons
- Clean folder header in Browse (up button, folder name and path) with a floating button for new files and folders
- Smooth, quick animations in Browse, which can be turned off
- Accent colours, customizable Home (reorder or hide sections), quick-access folders
- Settings for where tools save results (next to the original or in a Polo folder), vibration (with strength), animations, share Polo, rate Polo and send feedback

## Safe saving
Copying, pasting and saving go through a hidden temporary file that is renamed only when it is complete, so a failed or cancelled job doesn't leave a half-written file, and Find and replace keeps the original until the new version is ready.

## Where results are saved
By default, edits stay next to the original file. Things made from scratch (scans, QR codes, text read from a picture) go to the `Polo` folder, in `Images`, `Documents`, `Scans`, `QR codes`, `Archives` or `Media`. You can change this in Settings.

## Permissions
- **All files access** (`MANAGE_EXTERNAL_STORAGE`) on Android 11 and newer, or the standard storage permission on Android 10 and older. Needed to be a file manager. Polo does not ask on first launch: you can look around first, and it asks when a feature needs your files (tools that don't read files, such as the QR scanner, work without it).
- **Camera**, only when you use the QR scanner, text from a picture, or the document scanner.
- **Vibration**, a normal permission for tap feedback.
- No internet permission.

## Privacy
See [PRIVACY.md](PRIVACY.md). Polo works on your device only. Nothing is uploaded, and no personal data is collected.

## Build it
1. Install Flutter and the Android toolchain.
2. `flutter pub get`
3. `flutter run` on an Android device or emulator

Some features use native Android code (video and audio conversion and joining, GIF making, PDF drawing, compression and passwords, APK analysis, Open with). Use a full `flutter run`, not hot reload, after changing anything in `android/`.

## Credits
Built with Flutter and a handful of open-source packages, including pdfrx, Google ML Kit (text recognition and document scanner), AndroidX Media3 and PdfBox-Android.

## License
See [LICENSE](LICENSE).
