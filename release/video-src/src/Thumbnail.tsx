import React from 'react';
import {AbsoluteFill, Img, staticFile} from 'remotion';
import {FONT} from './ui';

export const Thumbnail: React.FC = () => (
  <AbsoluteFill style={{background: 'radial-gradient(ellipse 70% 70% at 75% 55%, rgba(139,124,255,.42), transparent 70%), linear-gradient(180deg, #05060f, #0b0d1f)'}}>
    <div style={{position: 'absolute', left: 64, top: 84, fontFamily: FONT, color: '#f5f5f7', width: 640}}>
      <div style={{display: 'flex', alignItems: 'center', gap: 18, marginBottom: 28}}>
        <Img src={staticFile('icon.png')} style={{width: 92, height: 92}} />
        <div style={{fontSize: 52, fontWeight: 700, letterSpacing: -1.5}}>Lidlog</div>
      </div>
      <div style={{fontSize: 96, fontWeight: 800, letterSpacing: -3.5, lineHeight: 0.98}}>Where did<br />your battery<br />
        <span style={{background: 'linear-gradient(90deg, #d9d3ff, #8B7CFF 50%, #6ee7b7)', WebkitBackgroundClip: 'text', color: 'transparent'}}>go overnight?</span></div>
      <div style={{fontSize: 30, color: '#a1a1a6', fontWeight: 600, marginTop: 26}}>Free, open source, for Mac</div>
    </div>
    <div style={{position: 'absolute', left: 760, top: 60, transform: 'rotate(3deg)', borderRadius: 18, overflow: 'hidden',
      boxShadow: '0 40px 120px rgba(0,0,0,.7), 0 0 0 1px rgba(255,255,255,.14)', width: 420}}>
      <Img src={staticFile('shots/menu-dark.png')} style={{width: '100%', display: 'block'}} />
    </div>
  </AbsoluteFill>
);
