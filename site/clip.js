/** Plays the recordings in Otto's claws together, and types on its face the line that causes each step. */
{
  const mac = document.getElementById('mac');
  const phone = document.getElementById('phone');
  const face = document.getElementById('line');
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const lines = [
    [0.1, 'press "Lantern Ridge"'],
    [1.6, 'press "Start hike"'],
    [3.9, 'press "North Star Hut"'],
    [6.7, 'press "Start hike"'],
  ];
  const lettersPerSecond = 36;

  const play = () => {
    for (const film of [mac, phone]) {
      if (still.matches) film.pause();
      else film.play().catch(() => {});
    }
  };

  const draw = () => {
    if (!mac.paused) {
      const now = mac.currentTime;
      if (!phone.seeking && Math.abs(phone.currentTime - now) > 0.15) phone.currentTime = now;
      const [start, text] = lines.findLast(([at]) => at <= now) ?? [now, ''];
      const typed = text.slice(0, Math.floor((now - start) * lettersPerSecond));
      if (face.textContent !== typed) face.textContent = typed;
    }
    requestAnimationFrame(draw);
  };

  still.addEventListener('change', play);
  play();
  draw();
}
