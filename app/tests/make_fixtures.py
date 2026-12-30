"""Makes tiny stand-in folders for the launcher's folder check. They hold no game data."""
import pathlib, struct, sys
def sfo(values):
    keys, data, entries = b'', b'', b''
    for k, v in sorted(values.items()):
        raw = v.encode() + b'\0'
        entries += struct.pack('<HHIII', len(keys), 0x0204, len(raw), len(raw), len(data))
        keys += k.encode() + b'\0'; data += raw
    start = 20 + len(entries)
    return b'\0PSF' + struct.pack('<IIII', 0x101, start, start + len(keys), len(values)) + entries + keys + data
def signed(encrypted):
    head = bytearray(32); head[:4] = b'\x4f\x15\x3d\x1d'; struct.pack_into('<H', head, 0x18, 1)
    return bytes(head) + struct.pack('<QQQQ', 2 if encrypted else 0, 0, 0, 0)
elf = b'\x7fELF' + bytes(60)
cases = {
    'good': ('CUSA00552', '01.00', elf), 'good-557-signed': ('CUSA00557', '01.00', signed(False)),
    'headers-only': ('CUSA00552', '01.00', elf), 'empty-archive': ('CUSA00552', '01.00', elf),
    'updated': ('CUSA00552', '01.11', elf), 'other': ('CUSA00900', '01.00', elf),
    'usa-552': ('CUSA00552', '01.00', elf), 'japan-554': ('CUSA00554', '01.00', elf), 'europe-556': ('CUSA00556', '01.00', elf),
    'europe-557': ('CUSA00557', '01.00', elf), 'asia-559': ('CUSA00559', '01.00', elf), 'left-behind': ('CUSA00558', '01.00', elf),
    'encrypted': ('CUSA00552', '01.00', signed(True)), 'damaged': ('CUSA00552', '01.00', b'x'),
}
out = pathlib.Path(sys.argv[1])
for name, (title, version, eboot) in cases.items():
    d = out / name; (d / 'sce_sys').mkdir(parents=True, exist_ok=True)
    (d / 'eboot.bin').write_bytes(eboot); (d / 'sce_sys/param.sfo').write_bytes(sfo({'TITLE_ID': title, 'APP_VER': version, 'TITLE': 'Fixture'}))
d = out / 'broken-sfo'; (d / 'sce_sys').mkdir(parents=True, exist_ok=True); (d / 'eboot.bin').write_bytes(elf)
(d / 'sce_sys/param.sfo').write_bytes(b'\0PSF' + struct.pack('<IIII', 0x101, 0xffffffff, 0xfffffff0, 0xffffffff) + b'\xff' * 64)
d = out / 'no-sfo'; d.mkdir(exist_ok=True); (d / 'eboot.bin').write_bytes(elf); (out / 'empty').mkdir(exist_ok=True)

for name in ['good','empty-archive','usa-552','japan-554','europe-556','europe-557','asia-559','left-behind']:
    for path in ['data.psarc', 'sce_module/libc.prx', 'sce_module/libSceFios2.prx'] + [
        'build/ps4/main/' + n for n in ('bin.psarc','core.psarc','common.psarc','sp-common.psarc','paks.txt','world-home.psarc','world-home-textures.psarc')]:
        f = out / name / path
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(b'' if name == 'empty-archive' and f.name == 'core.psarc' else b'test only')

# the game deep inside other folders, one of its own subfolders, and packed games
import shutil
shutil.copytree(out / 'good', out / 'nested/PS4/Games/CUSA00552', dirs_exist_ok=True)
(out / 'nested/Photos').mkdir(exist_ok=True)
shutil.copytree(out / 'headers-only', out / 'mixed/a-broken', dirs_exist_ok=True)
shutil.copytree(out / 'good', out / 'mixed/b-complete', dirs_exist_ok=True)
(out / 'packed').mkdir(exist_ok=True); (out / 'packed/game.pkg').write_bytes(b'test only')
