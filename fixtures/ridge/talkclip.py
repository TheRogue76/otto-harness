"""Makes the home page's film of talking to Otto from the cut film: the bar above the window, on the page's colour."""
import json, os, subprocess, sys
from PIL import Image, ImageDraw
BG = tuple(int(sys.argv[1][k:k + 2], 16) for k in (0, 2, 4)); n = len(json.load(open('bars.js.json'))); FADE, HOLD = 12, 24; W, H = 1100, 940
m = Image.new('L', (W * 2, 760 * 2), 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, W * 2 - 1, 760 * 2 - 1), 44, fill=255); m = m.resize((W, 760), Image.LANCZOS)
def at(k):
    o = Image.new('RGB', (W, H), BG); o.paste(Image.open(f'w/{k:04d}.jpg'), (0, 176), m)
    if os.path.exists(f'b/{k:04d}.png'):
        b = Image.open(f'b/{k:04d}.png'); z = W / 760; b = b.resize((round(b.width * z), round(b.height * z)), Image.LANCZOS); o.paste(b, ((W - b.width) // 2, 6), b)
    return o
first = at(0); p = subprocess.Popen(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', f'{W}x{H}', '-r', '30', '-i', '-', '-vf', 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p', '-c:v', 'libx264', '-crf', '21', '-preset', 'slow', '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-movflags', '+faststart', '-an', 'talk.mp4'], stdin=subprocess.PIPE)
for k in range(n + HOLD):
    f = at(min(k, n - 1)); left = n + HOLD - k
    if left <= FADE: f = Image.blend(first, f, (left - 1) / FADE)
    p.stdin.write(f.tobytes())
p.stdin.close(); p.wait(); first.save('talk-first.webp', quality=88); at(220).save('talk-still.webp', quality=90); print(os.path.getsize('talk.mp4'))
