# PFH5 .pack binary format (Total War: WARHAMMER III)

All integers are little-endian. Verified against vanilla packs and against an
RPFM-produced workshop pack.

## Header (28 bytes)

| Offset | Type    | Field               | Notes |
|--------|---------|---------------------|-------|
| 0      | char[4] | magic               | `PFH5` |
| 4      | uint32  | bitmask             | pack type in low bits; see below |
| 8      | uint32  | pack_file_count     | dependency count |
| 12     | uint32  | pack_file_index_size| bytes of dependency strings |
| 16     | uint32  | file_count          | number of files |
| 20     | uint32  | file_index_size     | bytes of the file index |
| 24     | uint32  | timestamp           | unix seconds |

### bitmask low bits (pack type)

| Value | Type    |
|-------|---------|
| 0     | Boot    |
| 1     | Release |
| 2     | Patch   |
| 3     | Mod     |
| 4     | Movie   |

Mods use `3`. Higher bits are optional flags
(e.g. `0x0100` extended header, `0x0040` index-with-timestamps, `0x0010` encrypted data);
a plain mod pack leaves them at 0.

## After the header

1. **Dependency strings** (only if `pack_file_count > 0`): each dependency path is
   NUL-terminated, backslash-separated.

2. **File index**: one entry per file, **sorted by path (case-insensitive)**:

   | Type    | Field         | Notes |
   |---------|---------------|-------|
   | uint32  | size          | stored/compressed size |
   | uint8   | is_compressed | `0` = stored, `1` = zstd |
   | char[]  | path          | backslash-separated, NUL-terminated |

   If the `index-with-timestamps` flag is set, a uint32 timestamp follows each `size`.

3. **File data**: the raw bytes of every file, concatenated in the same order as the
   index (for uncompressed entries this is just the file contents).

## Minimal writer

See `scripts/build_pack.py`. It writes a 28-byte header, no dependencies, an
uncompressed index, then the concatenated file data. Usage:

```
python scripts/build_pack.py <src_dir> <out_pack> [--type N]
```

Only the contents of `<src_dir>` are packed. Keep dev helpers out of `<src_dir>` so
they never end up inside the released pack.

## Minimal reader / verifier

See `scripts/read_pack.py`. It prints the header and file list so you can confirm the
packaged paths and sizes (a good sanity check after every build).

## Notes

- The engine **lower-cases pack-internal paths** when loading scripts, which is why a
  script mod's entry function must be all lower case (see `SKILL.md`).
- The engine historically expects ASCII pack file names; avoid non-ASCII pack filenames.
- Store files **uncompressed** (`is_compressed = 0`) for the simplest and most reliable
  output; compression (zstd) is optional.
