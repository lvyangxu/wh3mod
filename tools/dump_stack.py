"""Minidump stack probe: exception info, thread stacks, return-address scan."""
import struct
import sys
import os

STREAM_THREAD_LIST = 3
STREAM_MODULE_LIST = 4
STREAM_MEMORY_LIST = 5
STREAM_EXCEPTION = 6
STREAM_MEMORY64 = 9


def read_cstr(buf, off):
    ln = struct.unpack_from("<I", buf, off)[0]
    return buf[off + 4:off + 4 + ln].decode("utf-16-le", "replace")


class Dump:
    def __init__(self, path):
        with open(path, "rb") as f:
            self.buf = f.read()
        b = self.buf
        sig, ver, nstreams, dirrva = struct.unpack_from("<4sIII", b, 0)
        assert sig == b"MDMP", sig
        self.streams = {}
        for i in range(nstreams):
            st, size, rva = struct.unpack_from("<III", b, dirrva + i * 12)
            if st:
                self.streams[st] = (size, rva)
        self.modules = self._modules()
        self.mem = self._memory()

    def _modules(self):
        mods = []
        if STREAM_MODULE_LIST not in self.streams:
            return mods
        size, rva = self.streams[STREAM_MODULE_LIST]
        n = struct.unpack_from("<I", self.buf, rva)[0]
        off = rva + 4
        for i in range(n):
            base, size_img, checksum, tds, name_rva = struct.unpack_from("<QIIII", self.buf, off)
            mods.append((base, size_img, read_cstr(self.buf, name_rva)))
            off += 108
        return mods

    def _memory(self):
        out = []
        if STREAM_MEMORY_LIST in self.streams:
            size, rva = self.streams[STREAM_MEMORY_LIST]
            n = struct.unpack_from("<I", self.buf, rva)[0]
            off = rva + 4
            for i in range(n):
                start, dsize, drva = struct.unpack_from("<QII", self.buf, off)
                out.append((start, dsize, drva))
                off += 16
        if STREAM_MEMORY64 in self.streams:
            size, rva = self.streams[STREAM_MEMORY64]
            n, base_rva = struct.unpack_from("<QQ", self.buf, rva)
            off = rva + 16
            for i in range(n):
                start, dsize = struct.unpack_from("<QQ", self.buf, off)
                out.append((start, dsize, base_rva))
                base_rva += dsize
                off += 16
        out.sort()
        return out

    def module_for(self, addr):
        for base, size, name in self.modules:
            if base <= addr < base + size:
                return name, base, addr - base
        return None, 0, addr

    def exception(self):
        size, rva = self.streams[STREAM_EXCEPTION]
        thread_id = struct.unpack_from("<I", self.buf, rva)[0]
        er = rva + 8
        code, flags, nested, addr, nparams = struct.unpack_from("<IIQQI", self.buf, er)
        params = struct.unpack_from("<15Q", self.buf, er + 32)
        ctx_size, ctx_rva = struct.unpack_from("<II", self.buf, er + 152)
        return dict(thread=thread_id, code=code, flags=flags, addr=addr,
                    params=params[:nparams], ctx=(ctx_size, ctx_rva))

    def threads(self):
        out = []
        if STREAM_THREAD_LIST not in self.streams:
            return out
        size, rva = self.streams[STREAM_THREAD_LIST]
        n = struct.unpack_from("<I", self.buf, rva)[0]
        off = rva + 4
        for i in range(n):
            tid, susp, pri_c, pri = struct.unpack_from("<IIII", self.buf, off)
            teb = struct.unpack_from("<Q", self.buf, off + 16)[0]
            st_start, st_size, st_rva = struct.unpack_from("<QII", self.buf, off + 24)
            ctx_size, ctx_rva = struct.unpack_from("<II", self.buf, off + 40)
            out.append(dict(tid=tid, teb=teb, stack=(st_start, st_size, st_rva),
                            ctx=(ctx_size, ctx_rva)))
            off += 48
        return out

    def read_mem(self, addr, length):
        for start, dsize, rva in self.mem:
            if start <= addr and addr + length <= start + dsize:
                off = rva + (addr - start)
                return self.buf[off:off + length]
        return b""

    def scan_stack(self, start, size, limit=80):
        data = self.read_mem(start, size)
        hits = []
        for i in range(0, len(data) - 8, 8):
            v = struct.unpack_from("<Q", data, i)[0]
            m, b, o = self.module_for(v)
            if m:
                hits.append((start + i, m, o))
                if len(hits) >= limit:
                    break
        return hits


def main(path):
    d = Dump(path)
    ex = d.exception()
    print("=" * 78)
    print("dump:", os.path.basename(path))
    print("  exception: 0x%08X  addr=0x%016X  params=%s" %
          (ex["code"], ex["addr"], [hex(p) for p in ex["params"]]))
    name, base, off = d.module_for(ex["addr"])
    print("  faulting:  %s + 0x%X" % (os.path.basename(name), off))
    print("  memory ranges: %d, modules: %d, threads: %d" %
          (len(d.mem), len(d.modules), len(d.threads())))
    th = [t for t in d.threads() if t["tid"] == ex["thread"]]
    print("  faulting thread found:", bool(th))
    if th:
        t = th[0]
        s, sz, rva = t["stack"]
        print("  stack: 0x%016X size=%d" % (s, sz))
        hits = d.scan_stack(s, sz)
        print("  stack return-address candidates:")
        for addr, m, o in hits[:40]:
            print("    0x%016X  %-20s + 0x%X" % (addr, os.path.basename(m), o))


if __name__ == "__main__":
    for p in sys.argv[1:]:
        main(p)
