# Noboru-Mihon Catalogs

Catalogs (manga sources) for [Noboru-Mihon](https://github.com/austintorres578/NOBORU-Mihon),
the PS Vita manga reader, made automatically from the sites in
[keiyoushi/extensions-source](https://github.com/keiyoushi/extensions-source).

Keiyoushi's extensions are Android code, so they can't run on the Vita. Many of
them use shared site templates, though, and only change settings like the site
address. This repository has those templates rewritten in Lua for Noboru, and a
generator that reads each Keiyoushi site's settings and writes a Noboru catalog
file for it.

Templates so far:

| Template | Sites in Keiyoushi | Lua template |
| --- | --- | --- |
| Madara | 233 | `template/00_MadaraTheme.lua` |
| MangaThemesia (formerly WPMangaStream / WPMangaReader) | 109 | `template/00_MangaThemesia.lua` |
| ZeistManga (Blogger sites) | 36 | `template/00_ZeistManga.lua` |

How many catalogs each template gives, and how they did in the last test, is in
[REPORT.md](REPORT.md).

Sites with their own custom code are skipped for now; [REPORT.md](REPORT.md) lists
each catalog, whether its last test passed, and why skipped sites were skipped.

Hand-written catalogs are in `manual/` and are copied to `parsers/` as they are
(listed in `MANUAL` in `generator/generate.lua`):

| Catalog | Why |
| --- | --- |
| `[EN]MangaHub.lua` | Replaces MangaHub of Creckeryop/NOBORU-parsers (same ID, so library manga keep working). The site shows only 6 pictures per chapter without JavaScript; this one finds the rest on the image server. Move this repository above NOBORU-parsers in Extensions so its MangaHub is used. |

## Use it on the Vita

1. Open **Extensions** in Noboru-Mihon.
2. Choose **+ Add repository**. The keyboard starts with `https://github.com/`;
   finish it as `https://github.com/austintorres578/noboru-mihon-catalogs`.
3. Install the catalogs you want. The template files (`00_MadaraTheme.lua`,
   `00_MangaThemesia.lua`, `00_ZeistManga.lua`) are installed with the first one:
   catalogs need them.

Instead of the short name you can add the index, which lists names, languages and
NSFW flags without downloading every file first:
`https://raw.githubusercontent.com/austintorres578/noboru-mihon-catalogs/main/parsers/index.json`

Sites behind Cloudflare challenges don't work on the Vita, and sites change or
shut down often. If a catalog stops working, check REPORT.md or the error log
(`ux0:data/noboru/noboru.log`).

## How it updates

`.github/workflows/update.yml` runs every Monday (and when started by hand from
the Actions tab):

1. Downloads only the build files and Kotlin sources of Keiyoushi's extensions.
2. `generator/generate.lua` makes `parsers/*.lua` for every Madara,
   MangaThemesia and ZeistManga site whose settings the Lua templates understand.
3. `tester/test.lua` tries each catalog against its site (popular list, search,
   chapters, pages and the first image) with the same headers as the Vita.
4. A catalog that fails two runs in a row is left out of `parsers/index.json`.
5. Changes are committed, and the extension manager on the Vita shows updates.

## Run it on a PC

Needs Lua 5.3 or 5.4 and curl.

```
git clone --depth 1 --filter=blob:none --sparse https://github.com/keiyoushi/extensions-source.git ../keiyoushi
git -C ../keiyoushi sparse-checkout set --no-cone "/src/*/*/build.gradle.kts" "/src/*/*/src/**/*.kt"
git -C ../keiyoushi ls-files "src/*/*/build.gradle.kts" "src/*/*/src/*.kt" > ../files.txt
lua generator/generate.lua ../keiyoushi ../files.txt .
lua tester/test.lua parsers results.tsv 1 1 "[EN]Manhwatop.lua"
```

Set `NOBORU_TEST_VERBOSE=1` to see every request the tester makes, and
`NOBORU_TEST_COVERS=6` to also download the first 6 covers and note their average size.

## Credits

Site settings and the template logic come from
[keiyoushi/extensions-source](https://github.com/keiyoushi/extensions-source)
(Apache License 2.0). See [NOTICE](NOTICE) and [LICENSE](LICENSE).
