# Changelog

## 0.6.0

- Zoom in the editor: pinch, ⌘+ and ⌘−, or ⌘ with the mouse wheel, up to 400%; two fingers or the wheel scroll. ⌘0 shows the whole shot, ⌘1 is 100%, and the button in the corner switches between them.
- A long scrolling screenshot opens at a readable size, from its top. It used to be shrunk to the height of the screen.
- Arrows, text and other marks keep their usual size on long and large shots. They used to come out many times bigger in the saved picture.
- Edit Last Screenshot, and the recent shots in the menu, open with the marks you made, still editable. ⌘Z right after opening gives the shot as it was taken.
- Recent Recordings in the menu: a recording whose window was closed can be opened again, until Shotleaf restarts.
- The menu bar icon gets a dot when an update is out.
- Blur: click a word to blur just that word.
- A window captured with a click has clean, clear corners, without what was behind it. In a JPEG they are white.
- The magnifier no longer slows the editor down on a long shot.

## 0.5.3

- Recording with pauses: if the parts can't be joined into one video, each part is kept as its own video. They used to be lost at the next launch.
- Snippets: what you type right after an abbreviation stays, after the snippet (or at its {cursor}). It could be erased, or end up in the wrong place.

## 0.5.2

- Quitting, updating or restarting while recording saves the recording to the screenshots folder. It used to be lost.
- Watermark Photos and saving a snippets folder no longer replace files that are already there, or one photo with another of the same name: the new one becomes "photo 2.jpg".
- If a screenshot's edits can't be drawn (not enough memory), Shotleaf says so and copies nothing. It used to hand out the original, without the blur.
- Clipboard history: a card number or an access key inside a longer text ("Authorization: Bearer …", a line of a settings file) is now treated like one copied alone: kept for a minute, in memory only.
- Snippets: if you switch apps, click or move the caret while a snippet is being typed out, it stops instead of landing in the wrong place. Something you copy right after isn't replaced by the older clipboard.
- Opening a newer Shotleaf while an older copy is running offers to quit the old one. It used to just not open.
- Scrolling screenshot: after "Too fast", it goes on only from where it lost the page, so nothing is missing in the middle.
- Compressing a photo from a phone keeps it upright.
- An entry picked from Clipboard History in the menu bar is pasted right away, also before the clipboard panel was ever opened.
- Two quick presses of a screenshot shortcut no longer open two pickers on top of each other.

## 0.5.1

- Screenshots pasted into web apps such as ChatGPT or Claude no longer look washed out. A shot taken on an external monitor carried that monitor's colour profile, which macOS understands and websites ignore; screenshots are now always sRGB. Shots with edits, a backdrop or a watermark were already fine, which is why it happened only sometimes.

## 0.5.0

- Record the screen (⌘⇧6): choose an area, and a lime frame marks it while a small bar beside it has the time, Pause, Stop and Cancel (Stop is in the menu bar too, and ⌘⇧6 stops as well). The cursor and clicks are shown; the frame and bar are not, and there is no sound. The recording is an H.264 MP4 that plays in Telegram and on older phones.
- The recording opens in a window: trim it, then Copy (⏎), Drag, Save, make a GIF, or fit it under 8, 10 or 25 MB. A GIF is 12 frames a second, at most 960 px on the long side, smaller for a long clip.
- Copy Smaller in the screenshot window: a JPEG under 200 KB, 500 KB, 1 MB, 8 MB or 25 MB. It remembers the last size and can be dragged too. Plain Copy, drag and Share still give the full PNG.
- Clipboard history: ⌘K on an image offers "Compress to JPEG under…".
- Editor: - shrinks the image by 25 %, the shrink button's menu has long sides from 1920 down to 640 px, and the crop tool has 16:9, 1:1, 4:5 and 9:16.
- Shortcuts actions: Compress Image and Screenshot an Area.
- Compressing no longer freezes the window, and its error messages are readable and in Ukrainian.
- Recordings and compressed copies stay in a temporary folder until the next launch. Recording is local: nothing goes online, and screenshot links are still for pictures only.

## 0.4.0

- Text from Screenshot reads QR codes and barcodes too: what they hold comes first, and a link in the text opens with "Open Link".
- Screenshot Links in the menu bar menu: every link that still works, with time left, to copy, open or delete now, also after a restart (not just the last one).
- Clipboard actions (⌘K): convert a color between HEX and RGB, Base64 encode and decode.
- A deleted link stops showing within a minute (browsers kept it up to an hour).
- Settings no longer mention text completion, and three settings texts reworded in 0.3.0 are in Ukrainian again.
- Check for Updates says "up to date" instead of opening GitHub: it no longer uses GitHub's API, whose 60 checks an hour per address ran out behind a shared one. If GitHub can't be reached, it says so.
- Updates: the restart gives up if Shotleaf didn't quit, instead of waiting in the background for good.

## 0.3.0

- Text completion is gone, with its emoji picker and typo fixes: it held about 2.5 GB of memory while you typed and needed a 3.6 GB download. The first launch deletes the downloaded model (from `~/.cache/huggingface`) and the writing samples it kept. Accessibility is now only for snippets and pasting from the history.
- Shotleaf no longer uses any third-party libraries, so the download is smaller and the third-party licences page is gone.
- Text from a screenshot on a nearly full disk says so, instead of "CRImageReaderError" (macOS needs room to prepare text recognition).

## 0.2.2

- Text completion could take all the Mac's memory: while typing, the model kept freed memory for reuse, up to about 11 GB on a 16 GB Mac, until everything froze. It now keeps at most 256 MB over the model itself (about 2.5 GB in all), and runs one suggestion at a time.

## 0.2.1

- Clipboard panel: it opens without the search focused, so 1–9 paste a row at once. Typing a letter (or a click) starts the search, where digits are just digits; esc leaves the search with its results, and 1–9 paste from them. A search can now start with a number.
- Updates: a release must be signed with Shotleaf's update key, checked before the download is even opened (from this version on).
- Snippets: your clipboard comes back as soon as the app has taken the snippet, instead of after a fixed 0.4 s (a slow app no longer pastes the old clipboard).
- Text completion runs on the model library's current interface; the suggestions are the same.

## 0.2.0

- Privacy: **Learn my style** is off until you turn it on, and it keeps nothing until the completion model is downloaded. Texts with card numbers, tokens, emails or phone numbers are never kept. (It used to be on from the start and keep texts even without the model; **Forget what I wrote** in Settings › Completion deletes what was kept.)
- Privacy: the clipboard history and **Blur private info** also recognise JWTs and API keys from AWS, GitHub, GitLab and Google.
- Privacy: a copy made in an app under **Never in these apps** is skipped even if you switch to another app right after it.
- Screenshot links: a shot over 5 MB goes as a JPEG that fits instead of failing. The link service deletes a picture when its link expires (within 15 minutes), not up to a day later.
- Screenshot links: **Delete last link** in the link menu takes the picture off the server at once, before the link expires. Works with the free service and with your own server (update `shots.py` there).
- Saving twice in the same second keeps both files ("… 2.png") instead of replacing the first.
- Snippets: a `{clipboard}` whose text contains `{cursor}` or `{?…}` is pasted as it is.
- "Save at 1x" with **After a screenshot: Save** uses the scale of the screen the shot came from.
- Text over 1 MB isn't kept in the clipboard history, and so doesn't slow every copy down.
- Several copies in a row are written to the history file once, not once each.
- The completion model leaves memory after 10 minutes without use (about 2 GB back).
- Closed snippet and watermark windows and a long editing session use less memory.
- If a picture for the clipboard history or the recent screenshots can't be written (disk full), Shotleaf says so.
- Updates: a release tagged with a capital V is recognised.

## 0.1.9

- Settings, the setup guide and the one-time ask now say donations support the author's work on Shotleaf and other apps (there's no separate goal for Apple's developer licence any more).
- Clipboard: right-click an entry for paste, plain text, copy, pin, save as snippet, actions and delete.
- Clipboard: drag an entry onto **Snippets** to open them, then drop it on a folder to save it there. Entries can also be dragged into other apps.
- The **Snippets** button's tip is no longer cut off at the panel's edge.
- Editor: with **Blur** picked, **Blur private info** finds faces, emails, phone numbers, card numbers and tokens on the screenshot and blurs them in one step (one ⌘Z undoes it). It runs on your Mac.
- Editor: a **Magnifier** (with the arrow, box and oval, key L): a circle that shows what's under it twice as big. Blurred parts stay blurred in it.
- Editor: **⌘V** pastes a picture from the clipboard on top of the shot. Move it, or drag a corner to resize it (it keeps its shape).
- Finder: right-click any picture › **Open With › Shotleaf** to mark it up in the editor. Shotleaf never becomes the default app for pictures.
- **Combine Images…** in the menu: pick two or more pictures and they open in the editor as one, laid out in rows with a gap.
- Save as: **JPEG under 1 MB / 500 KB / 200 KB** for mail and chats: the best quality that fits, and a smaller picture only when it has to be.
- Snippets: an abbreviation always starts with **;** (or another symbol). A bare word like `mail` used to go off in the middle of ordinary typing ("mail", "mailbox", "e-mail"); now the editor puts the ; in front as you type, and existing ones get it too (`mail` → `;mail`).
- Memory: a closed screenshot window no longer stays in memory with its picture. After a day of screenshots Shotleaf could grow past 1.5 GB; now it stays near what it uses at launch (about 50 MB).

## 0.1.8

- Setup guide: after your first screenshot, closing the editor brings the guide back to the front. It used to end up behind every other window.
- The guide's last page asks for support with a proper card and button, and says what donations are for.

## 0.1.7

- A new setup guide. It starts by asking which tools you want, then asks only for the permissions those need, each explained where it's used. The completion model is clearly optional. Then you take your first screenshot right from the guide, and a last page shows how to use the rest.
- The guide no longer comes back at every launch for a permission that only a tool you turned off needs.
- The editor shows its main keys the first three times it opens: arrow, blur, crop and ⌘C. Close the hint and it stays gone.

## 0.1.6

- Privacy: text completion now stays off while macOS's secure input is on (password fields, `sudo` in a terminal, password managers), and in the apps listed in Settings › Clipboard › **Never in these apps**. That list now covers both the clipboard history and completion. Terminals are always left alone.
- **Report a Problem…** in the menu and in Settings opens a GitHub issue with your Shotleaf and macOS versions already filled in.
- Donations now go towards Apple's developer licence, so Shotleaf can install without the "Open Anyway" step. The site shows how much is collected.

## 0.1.5

- Fixed a crash: with text completion reading the screen, Shotleaf could quit when macOS couldn't read the text of a window.

## 0.1.4

- Privacy: text completion no longer takes what a password manager copies, a card number or an access token as a hint. Until now only the clipboard history skipped them, so the model could offer a just-copied password back as a suggestion (it never left the Mac). Both now go through one check. Thanks to the person who spotted it.

## 0.1.3

- Updates install themselves: **Update to Shotleaf…** in the menu downloads the new version, checks it against the release's checksum and Shotleaf's own signature, and restarts into it. No browser, no dragging, no "Open Anyway", and the settings and permissions stay. This works from 0.1.3 on; update to 0.1.3 itself by hand, quitting Shotleaf first.
- The disk image's window is light, so the names under the icons read on any Mac.

## 0.1.2

- Text from a screenshot: ⌘C copies all the text and closes the window, as in the screenshot editor. With part of the text selected, ⌘C copies just that and the window stays open.

## 0.1.1

- Shotleaf tells you when a new version is out: it checks GitHub at launch and once a day, and a newer release shows at the top of the menu and in Settings › General. "Check for Updates…" now answers right away. The check sends nothing about you and can be turned off in Settings › General.

## 0.1.0 — first public release

- Screenshots of an area, a window or the whole screen, with an editor: arrows, shapes, text, blur, crop, backgrounds and watermarks.
- Scrolling screenshots.
- Text from the screen, recognised on the Mac.
- Clipboard history with search, pinning, screenshots, and pasting several items at once.
- Snippets: abbreviations that expand anywhere, with dates, questions and pictures; folders can be shared or saved to Finder.
- Inline text completion from Gemma 4 E2B, running on the Mac.
- A setup guide for permissions and the completion model.
