"""Minimal minidump probe: exception record, faulting module, and a rough
call-stack reconstruction by scanning the faulting thread's stack for
addresses inside loaded modules.
"""
import struct
import sys
import os

STREAM_THREAD_LIST = 3
STREAM_MODULE_LIST = 4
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
        sig, ver, nstreams, dirrva, checksum, ts, flags = struct.unpack_from("<4sIIIIIQ", b, 0)
        assert sig == b"MDMP", sig
        self.streams = {}
        for i in range(nstreams):
            st, size, rva = struct.unpack_from("<III", b, dirrva + i * 12)
            self.streams.setdefault(st, []).append((size, rva))
        self.modules = self._modules()

    def _modules(self):
        mods = []
        if STREAM_MODULE_LIST not in self.streams:
            return mods
        size, rva = self.streams[STREAM_MODULE_LIST][0]
        n = struct.unpack_from("<I", self.buf, rva)[0]
        off = rva + 4
        for i in range(n):
            base, size_img, checksum, tds, name_rva = struct.unpack_from("<QIIII", self.buf, off)
            name = read_cstr(self.buf, name_rva)
            mods.append((base, size_img, name))
            off += 108
        return mods

    def module_for(self, addr):
        for base, size, name in self.modules:
            if base <= addr < base + size:
                return name, base, addr - base
        return None, 0, addr

    def exception(self):
        size, rva = self.streams[STREAM_EXCEPTION][0]
        thread_id = struct.unpack_from("<I", self.buf, rva)[0]
        er = rva + 8
        code, flags, nested, addr, nparams = struct.unpack_from("<IIQQI", self.buf, er)
        params = struct.unpack_from("<15Q", self.buf, er + 32)
        ctx_size, ctx_rva = struct.unpack_from("<II", self.buf, er + 32 + 120)
        return dict(thread=thread_id, code=code, flags=flags, addr=addr,
                    params=params[:nparams], ctx=(ctx_size, ctx_rva))

    def memory_ranges(self):
        if STREAM_MEMORY64 not in self.streams:
            return []
        size, rva = self.streams[STREAM_MEMORY64][0]
        n, base_rva = struct.unpack_from("<QQ", self.buf, rva)
        out = []
        off = rva + 16
        for i in range(n):
            start, dsize = struct.unpack_from("<QQ", self.buf, off)
            out.append((start, dsize, base_rva))
            base_rva += dsize
            off += 16
        return out

    def read_mem(self, addr, length):
        page = 0x1000
        start = addr - (addr % page)
        end = addr + length
        chunks = []
        for s, dsize, rva in self.memory_ranges():
            if s + dsize <= start or s >= end:
                continue
            a = max(s, start)
            b = min(s + dsize, end)
            chunks.append((a, self.buf[rva + (a - s): rva + (b - s)]))
        chunks.sort()
        blob = b"".join(c for _, c in chunks)
        return blob


def main(path):
    d = Dump(path)
    ex = d.exception()
    print("dump:", os.path.basename(path))
    print("exception code: 0x%08X  flags=%d  address=0x%016X" % (ex["code"], ex["flags"], ex["addr"]))
    print("params:", [hex(p) for p in ex["params"]])
    name, base, off = d.module_for(ex["addr"])
    print("faulting module: %s + 0x%X" % (name, off))
    print("thread id: %d" % ex["thread"])
    ctx_size, ctx_rva = ex["ctx"]
    print("context size:", ctx_size)
    # x64 CONTEXT: Rsp at 0xA8, Rip at 0x108
    try:
        rsp = struct.unpack_from("<Q", d.buf, ctx_rva + 0xA8)[0]
        rip = struct.unpack_from("<Q", d.buf, ctx_rva + 0x108)[0]
        print("rip=0x%016X rsp=0x%016X" % (rip, rsp))
        mod, b, o = d.module_for(rip)
        print("rip module: %s + 0x%X" % (mod, o))
        stack = d.read_mem(rsp, 0x2000)
        print("stack bytes:", len(stack))
        print("\n--- stack scan (addresses inside modules) ---")
        seen = 0
        for i in range(0, len(stack) - 8, 8):
            v = struct.unpack_from("<Q", stack, i)[0]
            m, b, o = d.module_for(v)
            if m:
                print("  rsp+0x%04X -> %s + 0x%X" % (i, os.path.basename(m), o))
                seen += 1
                if seen > 60:
                    break
    except Exception as e:  # noqa
        print("context parse failed:", e)
    print("\n--- modules (non-Windows) ---")
    for base, size, name in d.modules:
        low = name.lower()
        if "\\windows\\" in low or "\\winsxs\\" in low:
            continue
        print(" 0x%016X %10d %s" % (base, size, name))


if __name__ == "__main__":
    for p in sys.argv[1:]:
        main(p)
        print("=" * 70)
