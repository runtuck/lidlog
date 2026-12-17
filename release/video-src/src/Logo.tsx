import React from 'react';
import {FONT} from './ui';

export const ORANGE_GRAD = ['#F4A57E', '#D2663F'];

/** The ./ mark of the "./ tuck" wordmark. */
export const DotSlash: React.FC<{s: number; id: string}> = ({s, id}) => (
  <svg width={s} height={s} viewBox="0 0 100 100">
    <defs>
      <linearGradient id={id} x1="0" y1="0" x2="1" y2="1">
        <stop offset="0" stopColor={ORANGE_GRAD[0]} /><stop offset="1" stopColor={ORANGE_GRAD[1]} />
      </linearGradient>
    </defs>
    <circle cx="30" cy="72" r="9" fill={`url(#${id})`} />
    <rect x="52" y="14" width="15" height="72" rx="7.5" fill={`url(#${id})`} transform="rotate(22 59.5 50)" />
  </svg>
);

export const Wordmark: React.FC<{s: number; id: string}> = ({s, id}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: s * 0.04}}>
    <DotSlash s={s * 1.05} id={id} />
    <span style={{fontFamily: FONT, fontWeight: 800, fontSize: s, color: '#f5f5f7', letterSpacing: -s * 0.04, lineHeight: 1}}>tuck</span>
  </div>
);
