"""Turns the two films into videos of one length that loop together, with stills to match."""
import json, subprocess
from PIL import Image
FPS, TOTAL, FADE = 30, 10.8, 0.35
def make(n, start, crop, size):
    d = json.load(open(n + '.json')); fr = d['frames']; cache = {}
    def at(t):
        f = max((x for x in fr if x[0] <= max(t, fr[0][0])), key=lambda x: x[0])[1]
        if f not in cache: cache.clear(); cache[f] = Image.open(f).convert('RGB').crop(crop).resize(size, Image.LANCZOS)
        return cache[f]
    first = at(0).copy()
    p = subprocess.Popen(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', f'{size[0]}x{size[1]}', '-r', str(FPS), '-i', '-', '-vf', 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p', '-c:v', 'libx264', '-crf', '21', '-preset', 'slow', '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-movflags', '+faststart', '-an', n + '.mp4'], stdin=subprocess.PIPE)
    for k in range(int(TOTAL * FPS)):
        t = k / FPS; f = at(min(t - start, d['length'] - 0.05)) if t >= start else first
        if t > TOTAL - FADE: f = Image.blend(f, first, (t - TOTAL + FADE) / FADE)
        p.stdin.write(f.tobytes())
    p.stdin.close(); p.wait(); first.save(n + '-first.png'); at(d['length'] - 0.1).save(n + '-last.png')
    print(n, [(a[0], round(start + a[1], 2), a[3][:60]) for a in d['acts']])
make('macfilm', 0.0, (0, 0, 1800, 1344), (1200, 896))
make('iosfilm', 3.9, (40, 114, 684, 1454), (420, 874))
