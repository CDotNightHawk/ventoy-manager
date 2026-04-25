# ventoy-manager

A single-file shell script that organizes a Ventoy USB drive: it sorts ISOs
into category subfolders, gives every entry a clean display name in the boot
menu, fetches per-distro icons, and writes a tidy `ventoy.json`.

Drop `ventoy-manager.sh` at the root of your Ventoy data partition, run it,
done.

## What it does

When you run it from the drive root, it:

1. **Organizes** — every `.iso` / `.img` / `.wim` / `.vhd` / `.vhdx` / `.efi` /
   `.dmg` is moved into a category folder:
   - `Linux/`, `Windows/`, `BSD/`, `MacOS/`, `Android/`, `Utilities/`, `Other/`
2. **Cleans up names** — the original filenames stay on disk (so Ventoy's
   auto-install plugin keeps working) but each ISO gets a `menu_alias` in
   `ventoy.json` like `Ubuntu 24.04 Desktop`, `Fedora 40 Workstation`,
   `Debian 12.5 Netinst`, `Windows 11 24H2`, …
3. **Fetches icons** — pulls a curated set from
   [`AdisonCavani/distro-grub-themes`](https://github.com/AdisonCavani/distro-grub-themes)
   into `ventoy/themes/manager/icons/`, with class aliases so every menu entry
   resolves to a `<class>.png`.
4. **Writes `ventoy.json`** — emits `theme`, `menu_alias`, and `menu_class`
   blocks. Any other top-level keys you've already set (e.g. `auto_install`,
   `persistence`, `password`, `control`) are **preserved verbatim**, and the
   previous file is backed up to `ventoy.json.bak` on every run.

## Requirements

The script runs on your normal Linux machine while the Ventoy drive is
mounted. It depends on:

- `bash` ≥ 4
- `python3` (any 3.x)
- `find`, `tar`, `mv`, `mktemp`
- `curl` (only when fetching icons; first run only — they're cached after that)

No root required. Tested on Linux; should work on macOS / WSL too.

## Usage

```sh
# 1. drop the script at the root of the data partition
cp dist/ventoy-manager.sh /run/media/$USER/Ventoy/

# 2. run it (it figures out the root from its own location)
/run/media/$USER/Ventoy/ventoy-manager.sh
```

You can also run it without copying:

```sh
./ventoy-manager.sh --root /run/media/$USER/Ventoy
```

### Useful flags

```
--dry-run          Show planned changes; don't touch the disk
--skip-organize    Don't move ISOs into category subfolders
--skip-icons       Don't download / install icons
--skip-config      Don't (re)generate ventoy/ventoy.json
--refresh-icons    Re-download icon pack even if cache exists
--offline          Never try to fetch from the network
--force            Run even if the target doesn't look like a Ventoy drive
```

The first run takes a few seconds to fetch icons; subsequent runs are
near-instant.

## Example

Before:

```
/Ventoy
├── ubuntu-24.04.1-desktop-amd64.iso
├── Win11_24H2_English_x64.iso
├── debian-12.5.0-amd64-netinst.iso
├── archlinux-2024.05.01-x86_64.iso
├── FreeBSD-14.0-RELEASE-amd64-disc1.iso
├── clonezilla-live-3.1.2-22-amd64.iso
└── memtest86+-7.00.iso
```

After `./ventoy-manager.sh`:

```
/Ventoy
├── Linux/
│   ├── ubuntu-24.04.1-desktop-amd64.iso     # menu: "Ubuntu 24.04 Desktop"
│   ├── debian-12.5.0-amd64-netinst.iso      # menu: "Debian 12.5 Netinst"
│   └── archlinux-2024.05.01-x86_64.iso      # menu: "Arch Linux 2024.05"
├── Windows/
│   └── Win11_24H2_English_x64.iso           # menu: "Windows 11 24H2"
├── BSD/
│   └── FreeBSD-14.0-RELEASE-amd64-disc1.iso # menu: "FreeBSD 14.0"
├── Utilities/
│   ├── clonezilla-live-3.1.2-22-amd64.iso   # menu: "Clonezilla 3.1.2-22 Live"
│   └── memtest86+-7.00.iso                  # menu: "MemTest86+ 7.00"
└── ventoy/
    ├── ventoy.json
    └── themes/manager/
        ├── theme.txt
        └── icons/
            ├── ubuntu.png
            ├── win11.png
            ├── debian.png
            ├── arch.png
            ├── freebsd.png
            ├── clonezilla.png
            └── memtest86.png
```

## How matching works

The distro database lives in [`data/distros.tsv`](data/distros.tsv) — a
TAB-separated table of `(regex, display name template, category, class,
icon)`. The first matching rule wins; the catchall at the bottom keeps
unrecognized images from breaking the run. Editions like *Server / Desktop /
KDE / Live* come from a separate priority-ordered table:
[`data/editions.tsv`](data/editions.tsv).

To teach it about a new distro, just add a row to `distros.tsv` and rebuild.

## Development

```sh
make lint    # shellcheck
make test    # bats (~21 tests covering matching, normalization, end-to-end)
make build   # produce a single self-contained dist/ventoy-manager.sh
```

The `data/*.tsv` files are inlined into the bundled artifact at build time so
the deliverable is one file with no external dependencies beyond the runtime
ones listed above.

## Acknowledgements

- [Ventoy](https://www.ventoy.net/) — the bootable USB tool this is for.
- [`AdisonCavani/distro-grub-themes`](https://github.com/AdisonCavani/distro-grub-themes)
  for the consistent MIT-licensed distro icon set.

## License

[MIT](LICENSE).
