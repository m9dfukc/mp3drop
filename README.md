# MP3Drop

A tiny macOS app that turns WAV, AIFF, FLAC, ALAC/M4A, CAF (and MP3) into MP3s. You drop files onto a small field that sits on your desktop, and you get MP3s back.

![Animation: an audio file is dropped on the field, converted, and the MP3 is dragged into an upload box; then the same with ⇧ for a temporary MP3](docs/assets/demo.gif)

- **Desktop drop field.** The field sits above your desktop icons and below all windows, on every Space. You can drag it anywhere and it keeps its distance to the nearest corner, so it stays e.g. top left when you plug in a different monitor.
- **Two quality zones.** While you drag files over the field it splits into two halves: **top = high quality** (default VBR V0, ~245 kbps) and **bottom = small** (default VBR V6, ~115 kbps), which suits forums with upload limits.
- **Fit under X MB.** This preset picks the highest bitrate that keeps the file under 1, 2, 4 or 8 MB, or a size you enter.
- **Drag the result straight out.** When conversion finishes, the field shows the MP3 for 5 minutes (1, 5, 15 or 60 minutes, set in the menu; longer while your mouse is over it). You can drag it into a browser upload field, or click it to reveal the file in Finder. After that the field fades back to idle; the menu keeps a link to the last result while the file is still there.
- **Clear the field.** Click the × that appears on hover; the MP3 stays. ⇧-click also moves the MP3 to the Trash. Both are in the right-click menu too.
- **Temporary MP3s.** Hold ⇧ while dropping and the MP3 moves to the Trash after a while (10 minutes, 1 hour, 1 day or 7 days, set in the menu; default 1 hour). The original is never touched, and an MP3 you move, rename or change is kept. If the app was not running at that time, it catches up at the next launch. You can also mark or unmark the last result with a right-click, and *Scheduled deletions* in the menu lists all of them; click one to keep it.
- **Menu bar icon.** It holds the few settings, and you can also drop files onto it (⌥ while dropping = small preset, ⇧ = temporary).
- **Self-contained and tiny.** The app is about 0.7 MB. LAME is statically linked, so there are no runtime dependencies and nothing to install.
- **English and German.** The app follows the language of your system.

![All states of the field: idle, the two drop zones, drop with ⇧, converting, done, done with deletion time, and clearing with ×](docs/assets/states.png)

Output goes to **Downloads** by default. You can switch to Desktop, next to the original, or any folder you choose. Existing files are never overwritten: `song.mp3`, `song 2.mp3`, … Files from the small zone get a `-small` suffix. Dropped folders are searched recursively for audio files.

## Install

1. Download `MP3Drop.zip` from [Releases](../../releases), unzip it, and move `MP3Drop.app` to `/Applications`.
2. The app is ad-hoc signed, not notarized. The first time you open it, macOS blocks it. Go to **System Settings → Privacy & Security** and click **Open Anyway**, or run:

   ```bash
   xattr -dr com.apple.quarantine /Applications/MP3Drop.app
   ```

3. Optional: turn on *Launch at login* in the menu.

Requires macOS 13 or later on Apple Silicon (arm64).

## Usage

| Action | Result |
| --- | --- |
| Drop files/folders on the **top half** of the field | MP3 with the high preset |
| Drop on the **bottom half** | MP3 with the small preset (`-small.mp3`) |
| Drop on the **menu bar icon** (hold ⌥ for small) | same, without the desktop field |
| Drop on the app icon in Finder / *Open With* (hold ⌥ for small) | same |
| Hold ⇧ while dropping on the field or menu bar icon | the MP3 goes to the Trash later |
| Drag the field | move it |
| Double-click the field | file picker |
| After conversion: drag from the field | drag the MP3(s) anywhere, e.g. a browser upload |
| After conversion: click the field | reveal in Finder |
| After conversion: click the × (shown on hover) | clear the field, keep the MP3 |
| ⇧-click the × | clear the field and move the MP3 to the Trash |
| Right-click the field or click the menu bar icon | settings, last result, clear the field, scheduled deletions |

Presets: 320 kbps CBR · VBR V0 · V2 · V5 · 128 kbps CBR · V6 · 96 kbps CBR · V7 · 64 kbps mono · Fit under 1/2/4/8 MB or a custom size. Fit-to-size switches to mono below 64 kbps.

### Command line

The binary also works headless:

```bash
/Applications/MP3Drop.app/Contents/MacOS/MP3Drop --convert v0 in.wav out.mp3
```

Preset ids: `cbr320 v0 v2 v5 cbr128 v6 cbr96 v7 mono64 fit<MB>` (e.g. `fit2.5`).

## Build from source

You only need the Xcode Command Line Tools (`xcode-select --install`). No Xcode project, no package manager, nothing installed globally.

```bash
./build.sh            # → build/MP3Drop.app
```

`build.sh` runs `scripts/build-lame.sh`, which downloads LAME 3.100, verifies its SHA-256, and builds a static `libmp3lame.a` into `vendor/` (git-ignored). It then compiles the Swift sources with `swiftc` and ad-hoc signs the bundle. Decoding uses macOS's own AudioToolbox (`ExtAudioFile`), and encoding uses LAME (`-q 2`, with a Xing/LAME header so VBR durations are correct).

```
Sources/
  main.swift         entry point + CLI mode
  AppDelegate.swift  menu bar icon, menu, wiring
  DropField.swift    desktop-level window + drop/drag view
  Converter.swift    parallel job queue, output naming
  Encoder.swift      ExtAudioFile → LAME
  AutoDelete.swift   temporary MP3s → Trash
  Placement.swift    field position relative to the nearest screen corner
  Presets.swift      presets, fit-to-size math, en/de strings
  Settings.swift     UserDefaults
docs/assets/         images for this README
```

The images use the app's own drawing code on a simulated desktop. `scripts/make-docs.sh` regenerates them (needs `ffmpeg`), and `scripts/make-icon.sh` regenerates the app icon.

## License

MP3Drop is released under the [MIT License](LICENSE). It statically links [LAME](https://lame.sourceforge.io) (LGPL). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
