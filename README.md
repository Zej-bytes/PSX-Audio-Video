<img src="assets/Ada_PSX.jpg" alt="Short description of the image" width="500">

# PSX-Audio-Video (Ada/SPARK PlayStation 1 Media Converter)


A PlayStation 1 (PSX) disc scanner, audio/video/image decoder, and converter, written in **Ada 2012 / SPARK 2014** with native multi-core Ada concurrency and a zero-dependency Windows Desktop GUI + scriptable CLI.  AGPLv3 or later license
Create with AI assistance (Gemini 4 Neon).


## Highlights

- **SPARK Core (`src/core/`, `SPARK_Mode => On`)**:
  - 100% flow-proved (`gnatprove --mode=flow`: 0 errors, 0 warnings) with `Global => null` stateless, re-entrant codecs provably free of hidden shared mutable state.
  - **CD-ROM & ISO-9660**: Auto-detects 2048 (`.ISO`), 2336, 2352 (`.BIN`/`.CUE`), and 2448 (`.MDF`) sector images; parses Mode 1 / Mode 2 Form 1 & Form 2, XA subheaders, and ISO-9660 directory hierarchies with CD-XA extensions.
  - **Images (`TIM`)**: Decodes 4-bit CLUT, 8-bit CLUT, 15-bit direct RGB555 (+ STP transparency), and 24-bit direct RGB888 TIM graphics with multi-palette selection to **PNG** (pure SPARK encoder with CRC-32/Adler-32) or **BMP**.
  - **Audio (`XA` & `SPU/VAG`)**: Decodes 4-bit & 8-bit CD-XA ADPCM (18.9 / 37.8 kHz, mono/stereo) and SPU ADPCM / `.VAG` (all 5 PS1 hardware filters + loop flags) to 16-bit PCM **WAV**.
  - **Video (`MDEC`, `BS v1–v3`, `STR` & Game Variants)**: Complete MPEG-1 Table B.14 AC Huffman + Table B.12/B.13 v3 DC differential decoder, PS1 zig-zag/dequantization, overflow-free separable 8×8 integer IDCT, Rec.601 YCbCr→RGB24 (nearest & bilinear 4:2:0 chroma upsampling), standard STR demuxer, and game-specific variant support (**FF7**, **FF8**, **FF9**, **Chrono Cross**, **Serial Experiments Lain**, **Crusader**, **Policenauts**) exporting to **RIFF/AVI** (RGB24 + interleaved PCM16 + `idx1` index) or **PNG/BMP** image sequences.
- **Native Ada Concurrency (`src/concurrency/`)**:
  - **Parallel Intra-Frame Video Pipeline (`Video_Pipe`)**: Scales MDEC decoding across `System.Multiprocessors.Number_Of_CPUs` worker tasks using a bounded protected `Ring_Buffer` and a deadlock-free sliding-window `Reorder_Buffer` for bit-exact deterministic output regardless of `--jobs N`.
  - **Double-Buffered Read-Ahead Disc Scanner (`Scan_Pipe`)**: Overlaps 256-sector contiguous disk reads with SPARK `PSX.Index` sector claim parsing.
  - **Parallel Batch Extraction (`Batch_Pool`)**: Extracts TIM images and XA audio streams concurrently across CPU cores.
  - **Non-Blocking Native Win32 Desktop GUI (`psxdec_gui.exe`)**: Responsive UI thread with background Ada scan/preview/extract tasks, cooperative `Cancel_Token`, live `StretchDIBits` TIM/STR preview, and asynchronous `winmm` `waveOut` XA audio playback.

## Building (Windows with GNAT/SPARK 2021)

```powershell
# Compile Win32 resources, build CLI/GUI/tests, and run the AUnit test suite
powershell -ExecutionPolicy Bypass -File .\build.ps1

# Or run SPARK full SMT proof via Alire (GNATprove 16.1)
alr exec -- gnatprove -P psx_core.gpr --level=2 -j0 --report=statistics
```

## CLI Usage (`bin\psxdec_cli.exe`)

```powershell
# Scan a PS1 disc image and save a reusable .idx catalog
.\bin\psxdec_cli.exe scan game.cue -o game.idx

# Inspect an index file
.\bin\psxdec_cli.exe info game.idx

# Extract all media in parallel across CPU cores
.\bin\psxdec_cli.exe extract game.cue -x game.idx --all -o extracted --jobs 4 --vfmt avi --ifmt png

# Extract a specific item by ID
.\bin\psxdec_cli.exe extract game.cue -x game.idx -i 5 -o extracted --palette 1

# Convert a standalone .TIM, .VAG, .BS, .STR, or .XA file directly
.\bin\psxdec_cli.exe convert title.tim -o title.png --ifmt png
.\bin\psxdec_cli.exe convert voice.vag -o voice.wav
```

## Desktop GUI (`bin\psxdec_gui.exe`)

Launch `.\bin\psxdec_gui.exe` to browse disc images interactively, switch TIM palettes (`< Prev` / `Next >`), scrub STR video frames, play XA/CD-DA audio via Windows Audio, and run cancelable parallel batch extractions. During extraction, the right-hand preview pane displays the embedded animated GIF (overrideable at runtime by placing a custom `assets\extracting.gif` next to `psxdec_gui.exe`).
