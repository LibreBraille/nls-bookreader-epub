# nls-bookreader-epub

EPUB books in the **NLS eReader** book reader.

The eReader firmware still contains Humanware's full EPUB parser, but the NLS
build only accepts files named `.epubnls`, so ordinary `.epub` books never show up
on the shelf. This package makes the book reader accept plain `.epub` instead.
Books open with their own title, chapters and headings, just like the other
formats the reader supports.

It is an add-on for a [Cellshock](https://github.com/LibreBraille/cellshock)-rooted
NLS eReader and installs with `opkg` like the other Openbread packages.

## What it does, and what it does not

- **Does:** change the extension the reader matches from `.epubnls` to `.epub` in
  three firmware libraries.
- **Does not:** open DRM-protected EPUBs. Books must be DRM-free.
- **Trade-off:** files named `.epubnls` stop opening while the package is active.
  Rename them to `.epub`.

## How it works (reboot-safe, no firmware edits)

Three libraries compare file names against the literal `.epubnls`:

| Library | What the check controls |
| --- | --- |
| `libContentReader.so` | which files the shelf lists, which parser opens them, shelf metadata |
| `libhwcommon.so` | reading the chapter files inside the EPUB zip (`.epubnls/` paths) |
| `libBreadCommon.so` | the Book Reader's file list |

`/etc/init.d/S61nls-bookreader-epub` runs before `S62apps` starts the apps and
calls `/opt/bin/nls-bookreader-epub start`. For each library it:

1. copies the stock file to `/run/nls-bookreader-epub/` (tmpfs),
2. checks its SHA-256 against the firmware's patch table,
3. rewrites `.epubnls` to `.epub` in place (same length, NUL padded),
4. checks the patched SHA-256, and
5. bind-mounts the copy over `/usr/lib/<library>`.

It binds all three libraries or none, because a partial set would list `.epub`
books that then open empty. Any unknown firmware, changed library or failed step
leaves the reader stock. Booting without the package, or after `disable`, is fully
stock.

The repo ships no firmware bytes. The tables in
`data/opt/lib/nls-bookreader-epub/patches/<product>_<version>` hold only offsets
and hashes. Tables are included for NLS eReader 3.0.1 build 3486 and 3.1.0
build 4432.

Every app loads these libraries once at start, and `baker` cannot be restarted, so
changes take effect on reboot.

## Install

```sh
opkg install nls-bookreader-epub_*.ipk
# reboot when prompted
```

Copy `.epub` files into the books folder as usual. `opkg remove nls-bookreader-epub`
and reboot to go back to stock.

## Commands

```
nls-bookreader-epub check     # does this firmware have a table, and do the libraries match?
nls-bookreader-epub status    # active or inactive
nls-bookreader-epub enable    # turn on at next boot
nls-bookreader-epub disable   # back to stock at next boot
```

## Test

```sh
sh tests/test-patch.sh
```

The test runs the real control script against synthetic libraries. It checks the
patch path, the stock-hash guard, the all-or-nothing rule, `check`, and that the
shipped tables are well formed.

## Layout

| Path | Purpose |
| --- | --- |
| `data/opt/bin/nls-bookreader-epub` | control script (start/stop/enable/disable/check/status) |
| `data/opt/lib/nls-bookreader-epub/patches/` | per-firmware patch tables |
| `data/etc/init.d/S61nls-bookreader-epub` | thin boot hook |
| `tests/test-patch.sh` | patch-path test on synthetic libraries |

## License

MIT, matching the Cellshock project.
