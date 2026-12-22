#!/usr/bin/env python3

import sys
d = open(sys.argv[1], 'rb').read()
i = 14
while i < len(d):
    assert d[i:i+4] == b'MTrk', d[i:i+4]
    ln = int.from_bytes(d[i+4:i+8], 'big'); p = i + 8; end = p + ln
    tick = 0; print('--- track, len', ln)
    while p < end:
        v = 0
        while True:
            b = d[p]; p += 1; v = (v << 7) | (b & 0x7f)
            if not b & 0x80: break
        tick += v; st = d[p]; p += 1
        if st == 0xff:
            t = d[p]; p += 1; l = 0
            while True:
                b = d[p]; p += 1; l = (l << 7) | (b & 0x7f)
                if not b & 0x80: break
            print(f'tick {tick:6d} d {v:6d} meta {t:02x} len {l} {d[p:p+24]!r}')
            p += l
        elif st & 0xf0 in (0xc0, 0xd0):
            print(f'tick {tick:6d} d {v:6d} {st:02x} {d[p]:02x}'); p += 1
        else:
            print(f'tick {tick:6d} d {v:6d} {st:02x} {d[p]:02x} {d[p+1]:02x}'); p += 2
    i = end
