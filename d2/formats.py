"""Report what a set of SDL3 / SDL3_image / SDL3_mixer / SDL3_ttf DLLs supports.

    python formats.py <bin dir>[;<extra dll dir>...] <audio fixtures dir> <out.json> [emoji font...]

Needs no window or audio device. Image samples are written with Pillow into a
temp dir. Extra DLL dirs (e.g. SDL's ``optional`` folders) go on PATH, as
SDL loads optional libraries with LoadLibrary by name.
"""
import ctypes
import json
import os
import sys
import tempfile
from ctypes import c_bool, c_char_p, c_float, c_int, c_size_t, c_uint8, c_uint32, c_void_p

dirs = sys.argv[1].split(';')
fixtures = sys.argv[2]
out = sys.argv[3]
fonts = sys.argv[4:]
# D2_NO_PATH=1: only os.add_dll_directory, as in a delvewheel-repaired wheel.
if not os.environ.get('D2_NO_PATH'):
    os.environ['PATH'] = os.pathsep.join(dirs + [os.environ['PATH']])
for d in dirs:
    os.add_dll_directory(d)


def lib(name):
    for d in dirs:
        p = os.path.join(d, name + '.dll')
        if os.path.exists(p):
            return ctypes.CDLL(p)
    raise FileNotFoundError(name)


sdl = lib('SDL3')
img = lib('SDL3_image')
mix = lib('SDL3_mixer')
ttf = lib('SDL3_ttf')

sdl.SDL_GetError.restype = c_char_p
sdl.SDL_DestroySurface.argtypes = [c_void_p]
img.IMG_Load.restype = c_void_p
img.IMG_Load.argtypes = [c_char_p]
mix.MIX_Init.restype = c_bool
mix.MIX_GetAudioDecoder.restype = c_char_p
mix.MIX_GetAudioDecoder.argtypes = [c_int]
mix.MIX_LoadAudio.restype = c_void_p
mix.MIX_LoadAudio.argtypes = [c_void_p, c_char_p, c_bool]
mix.MIX_DestroyAudio.argtypes = [c_void_p]
ttf.TTF_Init.restype = c_bool
ttf.TTF_OpenFont.restype = c_void_p
ttf.TTF_OpenFont.argtypes = [c_char_p, c_float]
ttf.TTF_CloseFont.argtypes = [c_void_p]


class Color(ctypes.Structure):
    _fields_ = [('r', c_uint8), ('g', c_uint8), ('b', c_uint8), ('a', c_uint8)]


class Surface(ctypes.Structure):
    _fields_ = [('flags', c_uint32), ('format', c_uint32), ('w', c_int),
                ('h', c_int), ('pitch', c_int), ('pixels', c_void_p)]


ttf.TTF_RenderText_Blended.restype = ctypes.POINTER(Surface)
ttf.TTF_RenderText_Blended.argtypes = [c_void_p, c_char_p, c_size_t, Color]


def ver(v):
    return '%d.%d.%d' % (v // 1000000, v // 1000 % 1000, v % 1000)


def err():
    return (sdl.SDL_GetError() or b'').decode(errors='replace')


report = {
    'dirs': dirs,
    'path_set': not os.environ.get('D2_NO_PATH'),
    'versions': {
        'SDL3': ver(sdl.SDL_GetVersion()), 'SDL3_image': ver(img.IMG_Version()),
        'SDL3_mixer': ver(mix.MIX_Version()), 'SDL3_ttf': ver(ttf.TTF_Version()),
    },
    'dlls': sorted(
        f for d in dirs for f in os.listdir(d) if f.lower().endswith('.dll')),
}

mix.MIX_Init()
report['mixer_decoders'] = [
    mix.MIX_GetAudioDecoder(i).decode()
    for i in range(mix.MIX_GetNumAudioDecoders())]
audio = {}
for f in sorted(os.listdir(fixtures)):
    if not f.startswith('short1.'):
        continue
    a = mix.MIX_LoadAudio(None, os.path.join(fixtures, f).encode(), True)
    audio[f.split('.', 1)[1]] = 'ok' if a else err()
    if a:
        mix.MIX_DestroyAudio(a)
report['audio'] = audio

from PIL import Image  # noqa: E402

images = {}
tmp = tempfile.mkdtemp()
src = Image.new('RGBA', (16, 16), (200, 30, 30, 255))
samples = {
    'png': 'PNG', 'jpg': 'JPEG', 'bmp': 'BMP', 'gif': 'GIF', 'tga': 'TGA',
    'tif': 'TIFF', 'webp': 'WEBP', 'ppm': 'PPM', 'ico': 'ICO', 'pcx': 'PCX',
    'qoi': 'QOI', 'avif': 'AVIF', 'xbm': 'XBM',
}
for ext, fmt in samples.items():
    path = os.path.join(tmp, 'sample.' + ext)
    im = src.convert('RGB') if fmt in ('JPEG', 'PPM', 'PCX') else src
    im = im.convert('1') if fmt == 'XBM' else im
    try:
        im.save(path, fmt)
    except Exception as e:
        images[ext] = 'not written: %s' % e
        continue
    s = img.IMG_Load(path.encode())
    images[ext] = 'ok' if s else err()
    if s:
        sdl.SDL_DestroySurface(s)
svg = os.path.join(tmp, 'sample.svg')
with open(svg, 'w') as fh:
    fh.write('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16">'
             '<rect width="16" height="16" fill="red"/></svg>')
s = img.IMG_Load(svg.encode())
images['svg'] = 'ok' if s else err()
report['images'] = images

ttf.TTF_Init()
emoji = {}
text = '\U0001F600'.encode()
for font in fonts:
    f = ttf.TTF_OpenFont(font.encode(), 48.0)
    if not f:
        emoji[os.path.basename(font)] = 'open failed: ' + err()
        continue
    s = ttf.TTF_RenderText_Blended(f, text, len(text), Color(0, 0, 0, 255))
    if not s:
        emoji[os.path.basename(font)] = 'render failed: ' + err()
    else:
        sf = s.contents
        buf = ctypes.string_at(sf.pixels, sf.pitch * sf.h)
        colored = 0
        for y in range(sf.h):
            row = buf[y * sf.pitch:y * sf.pitch + sf.w * 4]
            for x in range(0, len(row), 4):
                b, g, r, a = row[x:x + 4]
                if a > 128 and max(r, g, b) - min(r, g, b) > 40:
                    colored += 1
        emoji[os.path.basename(font)] = {
            'size': [sf.w, sf.h], 'colored_pixels': colored}
        sdl.SDL_DestroySurface(s)
    ttf.TTF_CloseFont(f)
report['emoji'] = emoji

with open(out, 'w') as fh:
    json.dump(report, fh, indent=1)
print(json.dumps(report, indent=1))
