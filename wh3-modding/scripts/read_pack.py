"""
read_pack.py  --  minimal PFH5 .pack reader / verifier for Total War: Warhammer III.

Prints the header and the file list so you can sanity-check a pack after building.

Usage:
    python read_pack.py <pack> [--dump <index> <out_file>] [--verify <index> <src_file>]

  --dump   N  out_file   write the Nth stored file (0-based) to out_file
  --verify N  src_file   compare the Nth stored file with src_file; print MATCH/MISMATCH

The parser also understands the optional flags (extended header, index with
timestamps, encrypted index/data) well enough to walk a normal mod pack.
"""

import struct
import sys

# PFHFlags
HAS_EXTENDED_HEADER     = 0b0000_0001_0000_0000
HAS_ENCRYPTED_INDEX     = 0b0000_0000_1000_0000
HAS_INDEX_WITH_TIMESTAMPS = 0b0000_0000_0100_0000
HAS_ENCRYPTED_DATA      = 0b0000_0000_0001_0000


def read_u32(data, pos):
    return struct.unpack_from('<I', data, pos)[0], pos + 4


def read_cstr(data, pos):
    end = data.index(b'\x00', pos)
    return data[pos:end].decode('utf-8', 'replace'), end + 1


def parse(path):
    with open(path, 'rb') as f:
        data = f.read()
    magic = data[0:4].decode('ascii', 'replace')
    bitmask, pos = read_u32(data, 4)
    packs_count, pos = read_u32(data, pos)
    packs_index_size, pos = read_u32(data, pos)
    files_count, pos = read_u32(data, pos)
    files_index_size, pos = read_u32(data, pos)
    timestamp, pos = read_u32(data, pos)
    assert magic == 'PFH5', 'unexpected magic %r' % magic
    header = dict(magic=magic, bitmask=bitmask, packs_count=packs_count,
                  packs_index_size=packs_index_size, files_count=files_count,
                  files_index_size=files_index_size, timestamp=timestamp, header_end=pos)

    if bitmask & HAS_EXTENDED_HEADER:
        pos += 20

    pack_deps = []
    for _ in range(packs_count):
        name, pos = read_cstr(data, pos)
        pack_deps.append(name)
    header['dependencies'] = pack_deps

    entries = []
    for _ in range(files_count):
        size, pos = read_u32(data, pos)
        if bitmask & HAS_INDEX_WITH_TIMESTAMPS:
            _, pos = read_u32(data, pos)
        is_compressed = data[pos]
        pos += 1
        name, pos = read_cstr(data, pos)
        entries.append(dict(path=name, size=size, compressed=bool(is_compressed)))

    data_start = pos
    off = data_start
    for e in entries:
        e['offset'] = off
        off += e['size']
    header['data_start'] = data_start
    header['data_end'] = off
    header['file_size'] = len(data)
    header['data'] = data
    return header, entries


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)

    h, entries = parse(sys.argv[1])
    print('header:', {k: v for k, v in h.items() if k != 'data'})
    print('files:', len(entries))
    for i, e in enumerate(entries):
        print('  [%d] %10d  comp=%s  %s' % (i, e['size'], e['compressed'], e['path']))

    if '--dump' in sys.argv:
        i = sys.argv.index('--dump')
        idx = int(sys.argv[i + 1])
        out = sys.argv[i + 2]
        e = entries[idx]
        blob = h['data'][e['offset']:e['offset'] + e['size']]
        with open(out, 'wb') as f:
            f.write(blob)
        print('dumped file %d -> %s (%d bytes)' % (idx, out, len(blob)))

    if '--verify' in sys.argv:
        i = sys.argv.index('--verify')
        idx = int(sys.argv[i + 1])
        src = sys.argv[i + 2]
        e = entries[idx]
        blob = h['data'][e['offset']:e['offset'] + e['size']]
        with open(src, 'rb') as f:
            src_blob = f.read()
        ok = blob == src_blob
        print('verify file %d: %s (%d vs %d bytes)' %
              (idx, 'MATCH' if ok else 'MISMATCH', len(blob), len(src_blob)))


if __name__ == '__main__':
    main()
