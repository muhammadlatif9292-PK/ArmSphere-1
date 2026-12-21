import { useEffect, useRef } from 'react';

interface ChalkAtmosphereCanvasProps {
  enabled: boolean;
}

interface Mote {
  x: number;
  y: number;
  r: number;
  vy: number;
  vx: number;
  alpha: number;
  driftPhase: number;
}

/**
 * Subtle suspended magnesium-chalk motes inside the overhead warm light beam.
 * Strictly capped at 26 low-alpha particles, pauses when tab is hidden or
 * reduced motion is requested, and never intercepts pointer events.
 */
export function ChalkAtmosphereCanvas({ enabled }: ChalkAtmosphereCanvasProps) {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);

  useEffect(() => {
    if (!enabled) return;
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const motes: Mote[] = Array.from({ length: 24 }, (_, idx) => {
      const seed = (idx * 9301 + 49297) % 233280;
      const frac = seed / 233280;
      return {
        x: 0.22 + frac * 0.56,
        y: (idx * 0.173) % 1,
        r: 0.7 + (idx % 3) * 0.55,
        vy: 0.008 + (idx % 5) * 0.003,
        vx: ((idx % 2 === 0 ? 1 : -1) * (0.002 + (idx % 4) * 0.0008)),
        alpha: 0.08 + (idx % 4) * 0.045,
        driftPhase: idx * 0.9,
      };
    });

    let rafId = 0;
    let lastTime = performance.now();
    let width = 0;
    let height = 0;

    const resize = () => {
      const dpr = Math.min(window.devicePixelRatio || 1, 1.5);
      width = canvas.clientWidth;
      height = canvas.clientHeight;
      canvas.width = Math.max(1, Math.floor(width * dpr));
      canvas.height = Math.max(1, Math.floor(height * dpr));
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    };

    resize();
    window.addEventListener('resize', resize, { passive: true });

    const draw = (now: number) => {
      if (document.hidden) {
        lastTime = now;
        rafId = window.requestAnimationFrame(draw);
        return;
      }

      const dt = Math.min(0.05, (now - lastTime) / 1000);
      lastTime = now;

      ctx.clearRect(0, 0, width, height);

      for (const m of motes) {
        m.y -= m.vy * dt;
        m.x += Math.sin(now * 0.00045 + m.driftPhase) * m.vx * dt * 2.5;
        if (m.y < -0.04) {
          m.y = 1.04;
        }
        if (m.x < 0.12) m.x = 0.88;
        if (m.x > 0.88) m.x = 0.12;

        // Brighter near the warm overhead cone, fading silently at the edges
        const centerDist = Math.abs(m.x - 0.5) * 2;
        const beamFade = Math.max(0, 1 - centerDist * 1.15);
        const a = m.alpha * (0.28 + beamFade * 0.72);

        ctx.beginPath();
        ctx.arc(m.x * width, m.y * height, m.r, 0, Math.PI * 2);
        ctx.fillStyle = `rgba(242, 224, 186, ${a.toFixed(3)})`;
        ctx.fill();
      }

      rafId = window.requestAnimationFrame(draw);
    };

    rafId = window.requestAnimationFrame(draw);

    return () => {
      window.cancelAnimationFrame(rafId);
      window.removeEventListener('resize', resize);
    };
  }, [enabled]);

  if (!enabled) return null;

  return (
    <canvas
      ref={canvasRef}
      aria-hidden="true"
      className="pointer-events-none absolute inset-0 h-full w-full opacity-75"
    />
  );
}
