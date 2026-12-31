"""talkfilm.py <out> <x> <y> <w> <h> <seconds> <recording>: films Ridge and Otto's own windows while a recording is played to the bar."""
import json, os, shutil, subprocess, sys, threading, time
out, x, y, w, h, last, rec = sys.argv[1:]; last = float(last)
spikes = os.path.expanduser('~/Library/Application Support/otto/spikes')
shutil.rmtree(out, ignore_errors=True); os.makedirs(out)
t0 = time.time(); frames = []
def shoot(k):
    n = 0
    while time.time() - t0 < last:
        s = time.time(); slot = f'film{k}'
        r = subprocess.run(['otto-dev', 'spike', 'screen', x, y, w, h, slot, 'Ridge'], capture_output=True, text=True); e = time.time()
        if r.returncode == 0:
            f = f'{out}/{k}-{n:04d}.png'; shutil.copy(f'{spikes}/{slot}.png', f); frames.append(((s + e) / 2 - t0, f)); n += 1
        elif n == 0: print(r.stdout, r.stderr); return
T = [threading.Thread(target=shoot, args=(k,)) for k in range(4)]; [t.start() for t in T]
time.sleep(0.8); at = time.time() - t0; r = subprocess.run(['otto-dev', 'spike', 'talk-recording', rec], capture_output=True, text=True); print(r.stdout[:80], round(at, 2))
[t.join() for t in T]; frames.sort(); json.dump({'frames': frames, 'spoken': at, 'length': last}, open(out + '.json', 'w'))
print(out, len(frames), 'frames', round(len(frames) / last, 1), 'fps')
