"""talkcut.py <film> <from> <to>: cuts a film of talkfilm.py into Ridge's window (w/) and Otto's bar (b/), 30 pictures a second."""
import json, os, shutil, sys
from PIL import Image, ImageDraw
n, a, b = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]); d = json.load(open(n + '.json')); fr = d['frames']
shutil.rmtree('w', ignore_errors=True); shutil.rmtree('b', ignore_errors=True); os.makedirs('w'); os.makedirs('b')
WX, WY = d.get('win', [320, 140]); W = (WX * 2, WY * 2, (WX + 1100) * 2, (WY + 760) * 2); meta = []
def round_mask(size, r): m = Image.new('L', size, 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), r, fill=255); return m
for k in range(int((b - a) * 30)):
    t = a + k / 30; f = max((x for x in fr if x[0] <= max(t, fr[0][0])), key=lambda x: x[0])[1]; i = Image.open(f).convert('RGB')
    i.crop(W).resize((1100, 760), Image.LANCZOS).save(f'w/{k:04d}.jpg', quality=93)
    top = i.crop((1000, 0, 2500, W[1] - 2)).convert('L').point(lambda v: 255 if v > 9 else 0); box = top.getbbox(); m = None
    if box and box[2] - box[0] > 700 and box[3] - box[1] > 60:
        x0, y0, x1, y1 = box[0] + 1000, box[1], box[2] + 1000, box[3]
        if y1 >= W[1] - 4:
            y1 = W[1]; px = i.load()
            while y1 < W[1] + 300 and max(px[x0 + 10, y1]) < 60 and max(px[x1 - 10, y1]) < 60: y1 += 1
            if y1 > W[1]: y1 += 13
        c = i.crop((x0, y0, x1, y1)).convert('RGBA'); c.putalpha(round_mask(c.size, 40)); c.save(f'b/{k:04d}.png'); m = c.size
    meta.append(m)
json.dump(meta, open('bars.js.json', 'w')); print(len(meta), 'pictures', sorted({m for m in meta if m})[:12])
