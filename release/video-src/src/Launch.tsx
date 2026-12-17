import React from 'react';
import {AbsoluteFill, Audio, Img, Sequence, interpolate, staticFile, useCurrentFrame} from 'remotion';
import {ACCENT, FONT, GREEN, Headline, Kinetic, MacWindow, MONO, Popover, Pulse, Stage, fade, ramp, useSpring} from './ui';
import {Wordmark} from './Logo';

// Screenshots are rendered by the app itself: Lidlog --screenshots public/shots (demo data, 2x pixels).
const DETAIL_W = 2080;   // detail window shots are 1040 x 760 points
const MENU_W = 720;      // menu shot is 360 points wide

const smooth = (t: number) => t * t * (3 - 2 * t);

// ---------------------------------------------------------------- pieces
const MenuBar: React.FC<{blocked?: number; open?: number}> = ({blocked = 0, open = 0}) => (
  <div style={{position: 'absolute', top: 0, left: 0, right: 0, height: 40, background: 'rgba(28,30,44,.6)',
    backdropFilter: 'blur(20px)', display: 'flex', alignItems: 'center', justifyContent: 'flex-end', gap: 26, padding: '0 24px',
    fontFamily: FONT, fontSize: 17, color: '#fff', fontWeight: 500}}>
    <div style={{width: 34, height: 30, borderRadius: 6, display: 'flex', alignItems: 'center', justifyContent: 'center',
      position: 'relative', background: open > 0.05 ? 'rgba(255,255,255,.22)' : 'transparent'}}>
      {/* moon.zzz */}
      <svg width="22" height="22" viewBox="0 0 24 24" style={{position: 'absolute', opacity: 1 - blocked}}>
        <path d="M14.5 20.5A8.5 8.5 0 0 1 8 6.2a.6.6 0 0 0-.8-.7A9.5 9.5 0 1 0 19.3 17.6a.6.6 0 0 0-.7-.8 8.4 8.4 0 0 1-4.1 3.7z" fill="none" stroke="#fff" strokeWidth="1.6" />
        <path d="M14 3h4l-4 4h4M19 8h3l-3 3h3" fill="none" stroke="#fff" strokeWidth="1.4" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
      {/* cup.and.heat.waves */}
      <svg width="22" height="22" viewBox="0 0 24 24" style={{position: 'absolute', opacity: blocked}}>
        <path d="M4 11h12v4a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5zM16 12h1.5a2.5 2.5 0 0 1 0 5H15.5" fill="#ffb340" />
        <path d="M7 4c-1 1 1 2 0 3.5M10 3c-1 1.2 1 2.4 0 4.2M13 4c-1 1 1 2 0 3.5" fill="none" stroke="#ffb340" strokeWidth="1.4" strokeLinecap="round" />
      </svg>
    </div>
    <svg width="20" height="15" viewBox="0 0 20 15"><path d="M10 13.5l2.4-2.6a3.4 3.4 0 00-4.8 0zM5.3 8.6l1.6 1.7a4.5 4.5 0 016.2 0l1.6-1.7a6.8 6.8 0 00-9.4 0zM2 5.1l1.6 1.7a9.2 9.2 0 0112.8 0L18 5.1a11.5 11.5 0 00-16 0z" fill="#fff" /></svg>
    <div>Wed Dec 16&nbsp;&nbsp;7:32 AM</div>
  </div>
);

/** Part of a screenshot, cropped and scaled: shows region (x, y, w, h) of the image at display width `width`. */
const Crop: React.FC<{src: string; imgW: number; x: number; y: number; w: number; h: number; width: number;
  style?: React.CSSProperties; children?: React.ReactNode}> = ({src, imgW, x, y, w, h, width, style, children}) => {
  const s = width / w;
  return (
    <div style={{width, height: h * s, overflow: 'hidden', position: 'relative', borderRadius: 18, ...style}}>
      <Img src={staticFile(src)} style={{position: 'absolute', width: imgW * s, left: -x * s, top: -y * s}} />
      {children}
    </div>
  );
};

// ---------------------------------------------------------------- scenes
const Intro: React.FC = () => (
  <Stage glow={0.06}>
    <AbsoluteFill style={{justifyContent: 'center', alignItems: 'center'}}>
      <Kinetic words={['You', 'closed', 'the', 'lid', 'at', '82%.']} at={10} out={86} size={104} />
    </AbsoluteFill>
    <AbsoluteFill style={{justifyContent: 'center', alignItems: 'center'}}>
      <Headline text="You opened it at 61%." at={94} out={176} size={104} gradient />
    </AbsoluteFill>
  </Stage>
);

const Question: React.FC = () => (
  <Stage glow={0.12}>
    <AbsoluteFill style={{justifyContent: 'center', alignItems: 'center'}}>
      <Kinetic words={['So', 'what', 'happened', 'overnight?']} at={6} out={118} size={112} gap={9} />
    </AbsoluteFill>
  </Stage>
);

const Hero: React.FC = () => {
  const f = useCurrentFrame();
  const pop = useSpring(48, 17, 1);
  return (
    <Stage glow={ramp(f, 0, 60, 0.05, 0.26)} glowX={72} glowY={45}>
      <MenuBar open={ramp(f, 40, 48)} />
      <AbsoluteFill style={{left: 150, top: 330, width: 900}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 28, opacity: fade(f, 10, 30, 244, 260)}}>
          <Img src={staticFile('icon.png')} style={{width: 120, height: 120, transform: `scale(${useSpring(10, 14, 0.9)})`}} />
        </div>
        <div style={{height: 28}} />
        <Headline text="Lidlog" sub="Your Mac's night, in plain English." at={22} out={258} size={140} align="left" />
      </AbsoluteFill>
      <div style={{position: 'absolute', right: 120, top: 56, transformOrigin: '90% 0%', opacity: interpolate(pop, [0, 0.3], [0, 1]) * fade(f, 0, 1, 244, 260),
        transform: `translateY(${interpolate(pop, [0, 1], [-20, 0])}px) scale(${interpolate(pop, [0, 1], [0.94, 1]) * ramp(f, 60, 260, 1, 1.03)})`}}>
        <Popover src="shots/menu-dark.png" width={560} />
      </div>
    </Stage>
  );
};

const Sentence: React.FC = () => {
  const f = useCurrentFrame();
  const W = 1040;
  const s = W / 688;
  const z = ramp(f, 0, 200, 1, 1.05);
  return (
    <Stage glow={0.18}>
      <AbsoluteFill style={{alignItems: 'center', paddingTop: 70}}>
        <Headline text="One sentence. Every morning." at={6} out={208} size={78} />
      </AbsoluteFill>
      <div style={{position: 'absolute', left: (1920 - W) / 2, top: 200, opacity: fade(f, 4, 20, 196, 210), transform: `scale(${z})`}}>
        <Crop src="shots/menu-dark.png" imgW={MENU_W} x={16} y={150} w={688} h={436} width={W}
          style={{boxShadow: '0 40px 120px rgba(0,0,0,.6), 0 0 0 1px rgba(255,255,255,.1)'}}>
          <Pulse x={12 * s} y={142 * s} w={324 * s} h={148 * s} at={86} color={GREEN} r={24} />
          <Pulse x={352 * s} y={142 * s} w={324 * s} h={148 * s} at={104} color="#fb923c" r={24} />
          <Pulse x={12 * s} y={307 * s} w={324 * s} h={114 * s} at={122} color={ACCENT} r={24} />
          <Pulse x={352 * s} y={307 * s} w={324 * s} h={114 * s} at={140} color="#2dd4bf" r={24} />
        </Crop>
      </div>
    </Stage>
  );
};

const Reasons: React.FC = () => {
  const f = useCurrentFrame();
  const winW = 1180;
  const s = winW / DETAIL_W;
  const viewH = 860;
  const scroll = interpolate(f, [30, 120, 200, 260], [0, -1280 * s, -1280 * s, -1520 * s],
    {extrapolateLeft: 'clamp', extrapolateRight: 'clamp', easing: smooth});
  return (
    <Stage glowX={25} glowY={50}>
      <AbsoluteFill style={{left: 110, top: 300, width: 560}}>
        <Headline text="What woke it." sub="Each reason in plain English, with something you can try." at={8} out={262} size={84} align="left" />
      </AbsoluteFill>
      <div style={{position: 'absolute', left: 660, top: 110, opacity: fade(f, 0, 14, 256, 270),
        transform: `translateX(${ramp(f, 0, 30, 60, 0)}px)`}}>
        <MacWindow title="Lidlog" width={winW} height={viewH + 44}>
          <Img src={staticFile('shots/detail-nights-tall-dark.png')} style={{width: winW, transform: `translateY(${scroll}px)`}} />
        </MacWindow>
      </div>
    </Stage>
  );
};

const Timeline: React.FC = () => {
  const f = useCurrentFrame();
  const W = 1420;
  const z = ramp(f, 10, 230, 1, 1.08);
  const sweep = ramp(f, 40, 200);
  return (
    <Stage glowY={65}>
      <AbsoluteFill style={{alignItems: 'center', paddingTop: 64}}>
        <Headline text="Every wake, on a timeline." sub="See when the battery dropped, and who woke your Mac." at={6} out={238} size={78} />
      </AbsoluteFill>
      <div style={{position: 'absolute', left: (1920 - W) / 2, top: 220, opacity: fade(f, 0, 16, 226, 240), transform: `scale(${z})`,
        transformOrigin: '50% 30%'}}>
        <Crop src="shots/detail-nights-tall-dark.png" imgW={DETAIL_W} x={690} y={430} w={1360} h={830} width={W}
          style={{boxShadow: '0 40px 120px rgba(0,0,0,.6)'}}>
          <div style={{position: 'absolute', top: 0, bottom: 0, left: `${6 + sweep * 92}%`, width: 3, background: 'rgba(255,255,255,.55)',
            boxShadow: '0 0 24px rgba(255,255,255,.6)', opacity: fade(f, 40, 50, 192, 204)}} />
        </Crop>
      </div>
    </Stage>
  );
};

const Live: React.FC = () => {
  const f = useCurrentFrame();
  const blocked = ramp(f, 70, 82);
  const winW = 1120;
  const s = winW / DETAIL_W;
  return (
    <Stage glowX={60} glowY={40}>
      <div style={{position: 'absolute', inset: 0, transformOrigin: '100% 0%', transform: `scale(${interpolate(f, [0, 10, 95, 120], [2.4, 2.4, 2.4, 1], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp', easing: smooth})})`}}>
        <MenuBar blocked={blocked} />
        <Pulse x={1920 - 24 - 34 - 26 - 20 - 26 - 180 - 4} y={4} w={42} h={32} at={82} color="#ffb340" r={8} />
      </div>
      <AbsoluteFill style={{left: 110, top: 380, width: 560}}>
        <Headline text="Can your Mac sleep right now?" sub="The menu bar icon turns into a coffee cup when an app is keeping it awake." at={20} out={232} size={72} align="left" />
      </AbsoluteFill>
      <div style={{position: 'absolute', left: 730, top: 260, opacity: fade(f, 110, 128, 226, 240),
        transform: `translateY(${ramp(f, 110, 140, 40, 0)}px)`}}>
        <MacWindow title="Lidlog" width={winW} height={winW * 0.42 + 44}>
          <Img src={staticFile('shots/detail-live-dark.png')} style={{width: winW, display: 'block'}} />
          <Pulse x={80 * s} y={260 * s} w={1200 * s} h={250 * s} at={150} color="#ffb340" r={14} />
        </MacWindow>
      </div>
    </Stage>
  );
};

const Settings: React.FC = () => {
  const f = useCurrentFrame();
  const winW = 1100;
  return (
    <Stage glowX={70}>
      <AbsoluteFill style={{left: 1290, top: 360, width: 540}}>
        <Headline text="Find the setting that drains you." sub="One click opens the right pane in System Settings." at={8} out={198} size={72} align="left" />
      </AbsoluteFill>
      <div style={{position: 'absolute', left: 90, top: 230, opacity: fade(f, 0, 14, 186, 200), transform: `scale(${ramp(f, 0, 200, 1, 1.04)})`,
        transformOrigin: '0% 0%'}}>
        <MacWindow title="Lidlog" width={winW} height={winW * 0.52 + 44}>
          <Img src={staticFile('shots/detail-settings-dark.png')} style={{width: winW, display: 'block'}} />
        </MacWindow>
      </div>
    </Stage>
  );
};

const Week: React.FC = () => {
  const f = useCurrentFrame();
  const winW = 1440;
  return (
    <Stage glowY={70}>
      <AbsoluteFill style={{alignItems: 'center', paddingTop: 56}}>
        <Headline text="Your whole week, at a glance." at={6} out={198} size={78} />
      </AbsoluteFill>
      <div style={{position: 'absolute', left: (1920 - winW) / 2, top: 210, opacity: fade(f, 0, 14, 186, 200),
        transform: `translateY(${ramp(f, 0, 40, 50, 0)}px)`}}>
        <MacWindow title="Lidlog" width={winW} height={800 + 44}>
          <Img src={staticFile('shots/detail-week-dark.png')} style={{width: winW, display: 'block'}} />
        </MacWindow>
      </div>
    </Stage>
  );
};

const MD = `# Lidlog night report

**Tue, Dec 15 10:55 PM to Wed, Dec 16 7:31 AM**

Lost 8% in 8 h 36 min asleep, with 41 dark wakes,
mostly Wi-Fi or Bluetooth chip.

| Asleep | 8 h 36 min |
| Drain  | 0.9% per hour |
| Dark wakes | 41 |`;

const Export: React.FC = () => {
  const f = useCurrentFrame();
  const chars = Math.floor(interpolate(f, [20, 120], [0, MD.length], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'}));
  return (
    <Stage glowX={30}>
      <AbsoluteFill style={{left: 120, top: 380, width: 620}}>
        <Headline text="Copy it. Paste it anywhere." sub="Export a night or a week as Markdown, for a forum post or a support ticket." at={6} out={158} size={76} align="left" />
      </AbsoluteFill>
      <div style={{position: 'absolute', left: 860, top: 230, width: 940, height: 600, borderRadius: 18, padding: '36px 44px',
        background: '#12131c', boxShadow: '0 40px 120px rgba(0,0,0,.6), 0 0 0 1px rgba(255,255,255,.1)', opacity: fade(f, 0, 14, 146, 160),
        fontFamily: MONO, fontSize: 27, lineHeight: 1.5, color: '#d4d4e8', whiteSpace: 'pre-wrap'}}>
        {MD.slice(0, chars)}<span style={{opacity: Math.floor(f / 8) % 2 ? 1 : 0, color: ACCENT}}>▍</span>
      </div>
    </Stage>
  );
};

const Privacy: React.FC = () => {
  const f = useCurrentFrame();
  const lines: [string, string, number][] = [
    ['No network. No accounts. No analytics.', 'M2 8.8a15 15 0 0 1 20 0M5 12.5a10 10 0 0 1 14 0M8.5 16a5 5 0 0 1 7 0M12 19.5h.01M3 3l18 18', 40],
    ['No admin password. No helper tools.', 'M7 11V8a5 5 0 0 1 10 0v3h1.5v10h-13V11zM9.5 11h5V8a2.5 2.5 0 0 0-5 0z', 70],
    ['Reads only. Never changes a setting.', 'M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12zm10 3a3 3 0 1 0 0-6 3 3 0 0 0 0 6z', 100],
  ];
  return (
    <Stage glow={0.14}>
      <AbsoluteFill style={{justifyContent: 'center', alignItems: 'center'}}>
        <div>
          <Headline text="Private by design." at={4} out={196} size={100} gradient />
          <div style={{height: 56}} />
          {lines.map(([t, d, at]) => (
            <div key={t} style={{display: 'flex', alignItems: 'center', gap: 24, marginBottom: 28, fontFamily: FONT, fontSize: 40,
              fontWeight: 600, color: '#f5f5f7', opacity: fade(f, at, at + 18, 184, 198), transform: `translateY(${ramp(f, at, at + 26, 18, 0)}px)`}}>
              <svg width="44" height="44" viewBox="0 0 24 24"><path d={d} fill="none" stroke={ACCENT} strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>{t}
            </div>
          ))}
        </div>
      </AbsoluteFill>
    </Stage>
  );
};

const End: React.FC = () => {
  const f = useCurrentFrame();
  const icon = useSpring(6, 14, 0.9);
  return (
    <Stage glow={ramp(f, 0, 60, 0.05, 0.24)} glowY={40}>
      <AbsoluteFill style={{justifyContent: 'center', alignItems: 'center', opacity: 1 - ramp(f, 252, 270)}}>
        <Img src={staticFile('icon.png')} style={{width: 210, height: 210, transform: `scale(${icon})`}} />
        <div style={{height: 30}} />
        <Headline text="Lidlog" at={20} size={110} />
        <div style={{height: 20}} />
        <div style={{fontFamily: FONT, fontSize: 36, color: '#a1a1a6', fontWeight: 500, opacity: ramp(f, 46, 66)}}>Free and open source for macOS.</div>
        <div style={{height: 18}} />
        <div style={{fontFamily: FONT, fontSize: 34, color: '#f5f5f7', fontWeight: 600, opacity: ramp(f, 62, 82)}}>github.com/runtuck/lidlog</div>
        <div style={{height: 70}} />
        <div style={{opacity: ramp(f, 96, 120), transform: `translateY(${ramp(f, 96, 124, 16, 0)}px)`, display: 'flex',
          flexDirection: 'column', alignItems: 'center', gap: 16}}>
          <Wordmark s={54} id="endmark" />
          <div style={{fontFamily: FONT, fontSize: 28, fontWeight: 700, color: '#f5f5f7'}}>Useful apps. <span style={{color: '#a1a1a6'}}>Free and open source.</span></div>
        </div>
        <div style={{position: 'absolute', bottom: 40, fontFamily: FONT, fontSize: 17, color: '#6e6e73', opacity: ramp(f, 120, 140)}}>
          Independent project, not affiliated with Apple. Screens show demo data.</div>
      </AbsoluteFill>
    </Stage>
  );
};

// ---------------------------------------------------------------- timeline
const SCENES: [React.FC, number][] = [
  [Intro, 180], [Question, 120], [Hero, 260], [Sentence, 210], [Reasons, 270], [Timeline, 240],
  [Live, 240], [Settings, 200], [Week, 200], [Export, 160], [Privacy, 200], [End, 270],
];
export const TOTAL = SCENES.reduce((n, [, d]) => n + d, 0);
export const STARTS = SCENES.reduce<number[]>((a, [, d]) => [...a, a[a.length - 1] + d], [0]);

export const Launch: React.FC = () => {
  let at = 0;
  return (
    <AbsoluteFill style={{background: '#05060f'}}>
      {SCENES.map(([C, d], i) => {
        const from = at;
        at += d;
        return <Sequence key={i} from={from} durationInFrames={d}><C /></Sequence>;
      })}
      <Audio src={staticFile('audio/music.mp3')} volume={(fr) =>
        interpolate(fr, [0, 30, TOTAL - 90, TOTAL], [0, 0.9, 0.9, 0], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'})} />
    </AbsoluteFill>
  );
};
