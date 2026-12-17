import React from 'react';
import {Img, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig, Easing} from 'remotion';

export const FONT = '-apple-system, "SF Pro Display", "SF Pro Text", system-ui, "Helvetica Neue", sans-serif';
export const MONO = 'ui-monospace, "SF Mono", Menlo, monospace';
export const ACCENT = '#8B7CFF';
export const GREEN = '#4ADE80';
export const ease = Easing.bezier(0.22, 1, 0.36, 1);

export const fade = (f: number, a: number, b: number, c: number, d: number) =>
  interpolate(f, [a, b, c, d], [0, 1, 1, 0], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp', easing: ease});
export const ramp = (f: number, a: number, b: number, from = 0, to = 1) =>
  interpolate(f, [a, b], [from, to], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp', easing: ease});

/** Big Apple-style headline: fades up out of a soft blur. */
export const Headline: React.FC<{text: string; sub?: string; at?: number; out?: number; size?: number;
  align?: 'center' | 'left'; style?: React.CSSProperties; gradient?: boolean}> =
  ({text, sub, at = 0, out = 9999, size = 92, align = 'center', style, gradient}) => {
  const f = useCurrentFrame();
  const o = fade(f, at, at + 22, out - 14, out);
  const y = ramp(f, at, at + 30, 26, 0);
  const blur = ramp(f, at, at + 24, 14, 0);
  const so = fade(f, at + 12, at + 34, out - 14, out);
  return (
    <div style={{fontFamily: FONT, textAlign: align, color: '#f5f5f7', ...style}}>
      {text && <div style={{fontSize: size, fontWeight: 700, letterSpacing: -size * 0.03, lineHeight: 1.06, opacity: o,
        transform: `translateY(${y}px)`, filter: `blur(${blur}px)`,
        ...(gradient ? {background: 'linear-gradient(90deg, #d9d3ff, #8B7CFF 45%, #6ee7b7)',
          WebkitBackgroundClip: 'text', color: 'transparent'} : {})}}>{text}</div>}
      {sub && <div style={{fontSize: size * 0.36, fontWeight: 500, color: '#a1a1a6', marginTop: size * 0.26,
        letterSpacing: -0.3, opacity: so, transform: `translateY(${ramp(f, at + 12, at + 40, 16, 0)}px)`}}>{sub}</div>}
    </div>
  );
};

/** Words that land one after another. */
export const Kinetic: React.FC<{words: string[]; at: number; out: number; size?: number; color?: string; gap?: number}> =
  ({words, at, out, size = 96, color = '#f5f5f7', gap = 7}) => {
  const f = useCurrentFrame();
  return (
    <div style={{fontFamily: FONT, fontSize: size, fontWeight: 700, letterSpacing: -size * 0.03, color, display: 'flex',
      flexWrap: 'wrap', justifyContent: 'center', gap: `0 ${size * 0.26}px`}}>
      {words.map((w, i) => {
        const a = at + i * gap;
        return <span key={i} style={{opacity: fade(f, a, a + 14, out - 12, out), display: 'inline-block',
          transform: `translateY(${ramp(f, a, a + 20, 30, 0)}px)`, filter: `blur(${ramp(f, a, a + 16, 10, 0)}px)`}}>{w}</span>;
      })}
    </div>
  );
};

/** A glowing pulse ring, for "look here". */
export const Pulse: React.FC<{x: number; y: number; w: number; h: number; at: number; color: string; r?: number}> =
  ({x, y, w, h, at, color, r = 18}) => {
  const f = useCurrentFrame();
  if (f < at || f > at + 46) return null;
  const s = ramp(f, at, at + 46, 1, 1.05);
  const o = interpolate(f, [at, at + 6, at + 46], [0, 0.95, 0], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
  return <div style={{position: 'absolute', left: x, top: y, width: w, height: h, borderRadius: r, opacity: o,
    boxShadow: `0 0 0 4px ${color}, 0 0 60px ${color}`, transform: `scale(${s})`}} />;
};

/** A macOS window frame around a screenshot. */
export const MacWindow: React.FC<{title?: string; width: number; height: number; children: React.ReactNode;
  style?: React.CSSProperties}> = ({title, width, height, children, style}) => (
  <div style={{width, height, borderRadius: 14, overflow: 'hidden', background: '#212123', position: 'relative',
    boxShadow: '0 50px 140px rgba(0,0,0,.7), 0 0 0 1px rgba(255,255,255,.12)', fontFamily: FONT, ...style}}>
    <div style={{height: 44, background: '#2a2a2d', display: 'flex', alignItems: 'center', padding: '0 16px', gap: 9,
      borderBottom: '1px solid rgba(0,0,0,.5)'}}>
      {['#ff5f57', '#febc2e', '#28c840'].map((c) => <div key={c} style={{width: 13, height: 13, borderRadius: '50%', background: c}} />)}
      <div style={{flex: 1, textAlign: 'center', color: '#d0d0d4', fontSize: 15, fontWeight: 600, marginRight: 70}}>{title}</div>
    </div>
    <div style={{position: 'absolute', top: 44, left: 0, right: 0, bottom: 0, overflow: 'hidden'}}>{children}</div>
  </div>
);

/** The menu bar popover: a rounded panel holding the real menu screenshot. */
export const Popover: React.FC<{src: string; width: number; style?: React.CSSProperties; children?: React.ReactNode}> =
  ({src, width, style, children}) => (
  <div style={{width, borderRadius: 16, overflow: 'hidden', position: 'relative',
    boxShadow: '0 40px 120px rgba(0,0,0,.7), 0 0 0 1px rgba(255,255,255,.14)', ...style}}>
    <Img src={staticFile(src)} style={{width: '100%', display: 'block'}} />
    {children}
  </div>
);

/** Night sky stage: deep blue with a soft violet glow and a few slow stars. */
export const Stage: React.FC<{children: React.ReactNode; glowX?: number; glowY?: number; glow?: number; stars?: boolean}> =
  ({children, glowX = 50, glowY = 55, glow = 0.22, stars = true}) => {
  const f = useCurrentFrame();
  const dx = Math.sin(f / 90) * 4;
  const pts = Array.from({length: 46}, (_, i) => ({x: (i * 397) % 1920, y: (i * 251) % 1080, s: 1 + (i % 3), p: i}));
  return (
    <div style={{position: 'absolute', inset: 0, overflow: 'hidden',
      background: `radial-gradient(ellipse 60% 55% at ${glowX + dx}% ${glowY}%, rgba(139,124,255,${glow}), transparent 70%), linear-gradient(180deg, #05060f, #0b0d1f)`}}>
      {stars && pts.map((p) => <div key={p.p} style={{position: 'absolute', left: p.x, top: p.y, width: p.s, height: p.s,
        borderRadius: '50%', background: '#fff', opacity: 0.12 + 0.18 * (0.5 + 0.5 * Math.sin(f / 30 + p.p))}} />)}
      {children}
    </div>
  );
};

export const useSpring = (at: number, damping = 18, mass = 0.9) => {
  const f = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: f - at, fps, config: {damping, mass, stiffness: 90}});
};
