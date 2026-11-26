# Spike: WhatsApp pre-filled links (Phase 0)

**Question:** can a full, sectioned community announcement reach WhatsApp intact through a
pre-filled link, on every kind of device the announcers use?

## Files

- `page.html`: the test page in the form published as a claude.ai Artifact (no `<html>`/`<head>`
  wrapper; the Artifact host adds it). Results sync across devices through the Artifact's database.
- `index.html`: the same page wrapped as a normal web page, for serving yourself. Results are
  stored in that browser only. Rebuild it after editing `page.html`:
  ```sh
  { printf '<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">\n</head>\n<body>\n'; cat page.html; printf '\n</body>\n</html>\n'; } > index.html
  ```

## Test messages

| id | Chars | `wa.me` URL length | Purpose |
|---|---|---|---|
| youth-digest | 1,166 | 2,412 | Real format, expected size |
| youth-sat | 1,009 | 1,730 | Four long lesson links + assignments |
| primary-digest | 597 | 1,334 | Primary format |
| youth-plain | 1,116 | 2,042 | No emoji; shows how much emoji add to the encoded length |
| stress-2x | 2,113 | 4,355 | Room to grow (e.g. Young Women split) |
| stress-4x | 4,013 | 8,247 | Looking for the breaking point |
| stress-8x | 7,813 | 16,031 | Far beyond real use |

Every message ends with `🔚 END OF TEST · <id> · <n> chars`. If that line is missing, the
message was cut off.

## Methods tested

`https://wa.me/?text=`, `https://api.whatsapp.com/send?text=`, `whatsapp://send?text=`, the Web
Share sheet (only shown where the browser supports it), and Copy → paste.

## Caveats

- **The claude.ai viewer** opens `https://` links in a new tab, which should hand off to WhatsApp.
  It blocks the Web Share sheet and may block `whatsapp://`. Those two methods need the standalone
  `index.html` served over **HTTPS**, which is how the real app will run.
- **Serving `index.html` over plain HTTP on the LAN** (`python3 -m http.server 8000`) is enough
  for the link methods. Share and clipboard need HTTPS.

## Results (2026-11-24)

| Device | Message | wa.me | api.whatsapp.com | whatsapp:// | Share sheet | Copy/paste |
|---|---|---|---|---|---|---|
| Android | youth-digest (2,412-char link) | ✓ | ✓ | ✗ | ✗ | ✓ |
| Android | stress-8x (16,031-char link) | ✓ | ✓ | ✗ | ✗ | ✓ |
| iPhone | — | not tested | | | | |
| Desktop | — | not tested | | | | |

- **`wa.me` handled a 7,813-character message (16,031-character link) intact on Android.** That's
  about 6.6× a normal week. The real limit is higher than anything tested.
- `whatsapp://` and the share sheet failed as expected inside the claude.ai viewer; this says
  nothing about how they'd behave in the real app. They aren't needed, since `wa.me` works.
- **Conclusion:** assisted send with `wa.me` is viable. The length budget and safeguards are in
  `docs/MESSAGES.md`.
- **Still to do:** test on iPhone (youth digest + stress-8x) if any announcer uses one.
