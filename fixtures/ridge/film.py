"""Films one window with the dev helper's own capture while Otto acts in it.
film.py <out> <x> <y> <w> <h> <app shown> <app acted in> <line@seconds>…"""
import json, os, shutil, subprocess, sys, threading, time
out, x, y, w, h, shown, app, *acts = sys.argv[1:]
spikes = os.path.expanduser('~/Library/Application Support/otto/spikes')
shutil.rmtree(out, ignore_errors=True); os.makedirs(out)
t0 = time.time(); last = max(float(a.rsplit('@', 1)[1]) for a in acts) + 3.0; frames = []; log = []
def shoot(k):
    n = 0
    while time.time() - t0 < last:
        s = time.time(); slot = f'film{k}'
        r = subprocess.run(['otto-dev', 'spike', 'screen', x, y, w, h, slot, shown], capture_output=True, text=True); e = time.time()
        if r.returncode == 0:
            f = f'{out}/{k}-{n:04d}.png'; shutil.copy(f'{spikes}/{slot}.png', f); frames.append(((s + e) / 2 - t0, f)); n += 1
threads = [threading.Thread(target=shoot, args=(k,)) for k in range(4)]
[t.start() for t in threads]
for a in acts:
    line, at = a.rsplit('@', 1); time.sleep(max(0, float(at) - (time.time() - t0))); s = time.time() - t0
    r = subprocess.run(['otto-dev', 'do', '-a', app, line], capture_output=True, text=True); log.append([line, s, time.time() - t0, r.stdout.strip()[:120]])
[t.join() for t in threads]; frames.sort()
json.dump({'frames': frames, 'acts': log, 'length': last}, open(out + '.json', 'w'), indent=1)
print(out, len(frames), 'frames', round(len(frames) / last, 1), 'fps'); print(*log, sep='\n')
