import React from 'react';
import './squeeze.css';

const full = 'M-16 -14 Q-20 -17 -19 -28 L-22 -62 Q-25 -83 -29 -102 L29 -102 Q24 -84 22 -62 L19 -28 Q20 -17 16 -14 Z';
const pinched = 'M-16 -14 Q-20 -17 -20 -28 L-21 -62 Q-4 -74 -29 -102 L29 -102 Q4 -74 21 -62 L20 -28 Q20 -17 16 -14 Z';

function Tube({finished}) {
  const animate = !finished && !window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  return (
    <svg className="tube" viewBox="0 -9 202 155" aria-hidden="true" fill="#fff5ce" stroke="#291c32"
      strokeWidth="2.6" strokeLinejoin="round" strokeLinecap="round">
      <defs>
        <pattern id="dots" width="5" height="5" patternUnits="userSpaceOnUse">
          <circle cx="2.5" cy="2.5" r="1" stroke="none" fill="#007866" />
        </pattern>
        <path id="glint" d="M0 -12 Q1 0 10 0 Q1 1 0 12 Q-1 1 -10 0 Q-1 0 0 -12Z" />
      </defs>
      <ellipse cx="104" cy="80" rx="76" ry="55" fill="url(#dots)" stroke="none" />
      <path fill="#fff4cc" stroke="none" d="M75 26L84 54 117 18 105 53 161 55 130 73 190 96 132 93 149 126 102 108 64 133 65 111 5 113 48 89 9 67 57 70 36 33 73 58Z" />
      <g className="sparkles" strokeWidth="1.7">
        <use href="#glint" x="30" y="46" fill="#ffdf29" />
        <use href="#glint" x="166" y="98" />
        <use href="#glint" x="79" y="21" fill="#fff" />
      </g>
      <ellipse cx="80" cy="131" rx="53" ry="5" fill="#147268" stroke="none" />
      <path d="M16 115H130L117 125Q113 129 103 129H43Q35 129 30 125Z" />
      <ellipse cx="73" cy="115" rx="57" ry="6" fill="#fffdf3" />
      <g className="dollop">
        <path fill="#ff4025" d="M39 115Q39 108 50 106Q50 100 59 100Q68 99 70 91Q78 96 80 101Q94 101 95 108Q106 108 107 115Q76 121 39 115Z" />
        <path stroke="none" fill="#ba1630" d="M43 114Q83 115 91 106L90 110L100 111L105 114Q84 119 43 114Z" />
        <path d="M56 106L65 104" stroke="#ffac59" strokeWidth="3" />
      </g>
      <g className="ribbon" fill="none">
        <path d="M84 86Q69 95 74 99T65 109" strokeWidth="10" />
        <path d="M84 86Q69 95 74 99T65 109" stroke="#ff4025" strokeWidth="6" />
      </g>
      <g transform="translate(82 88) rotate(52)">
        <path d="M-16 -15L-6 -7V0H6V-7L16 -15Z" />
        <path d="M-7 -4H7M-7 -1H7" fill="none" strokeWidth="1.5" />
        <path d={animate ? full : pinched} fill="#ffdc27">
          {animate && <animate attributeName="d" dur="1.5s" repeatCount="indefinite" keyTimes="0;.18;.46;.72;1"
            values={[full,full,pinched,pinched,full].join(';')} />}
        </path>
        <path fill="#e9910e" stroke="none" d="M14 -61L19 -61 18 -25Q18 -16 13 -16H-13L9 -21Z" />
        <path d="M-16 -57L-14 -24" stroke="#fff9ac" strokeWidth="3" />
        <path d="M-30 -108H30V-100H-30Z" fill="#ffdd29" />
        <path d="M-27 -104H27M-21 -96L-11 -86M22 -97L14 -89" strokeWidth="1.5" />
        <path d="M-12 -66L-7 -73M11 -66L7 -73" strokeWidth="1.6" />
        <g transform="translate(0 -45) rotate(-90)" strokeWidth="1.7">
          <rect x="-25" y="-13" width="50" height="26" rx="13" fill="#ea2921" />
          <text x="0" y="5" textAnchor="middle" fill="#fff5ce" stroke="none" fontFamily="Georgia, serif"
            fontWeight="bold" fontStyle="italic" fontSize="17" letterSpacing="-.7">Paste</text>
        </g>
      </g>
      <g transform="translate(139 120)" strokeWidth="2">
        <path fill="#ff3926" d="M0 -10C25 -20 23 19 1 15C-20 18 -25 -19 0 -10Z" />
        <path fill="#ba1630" stroke="none" d="M13 -7Q22 2 9 12Q0 17 -10 10Q11 12 13 -7Z" />
        <path d="M-11 -1Q-10 -5 -7 -5" fill="none" stroke="#ffbe74" strokeWidth="3" />
        <path d="M0 -10L-11 -15 -5 -9 -12 -7 -3 -7 0 -2 2 -8 12 -8 6 -11 10 -16 2 -13 0 -20Z" fill="#159562" strokeWidth="1.4" />
      </g>
    </svg>
  );
}

export function Squeeze({state}) {
  const done = state === 'squeezed';
  if (!done && state !== 'squeezing') {
    return <div className="import-note" role="status">
      {state.issue || (state === 'done' ? 'Files imported' : 'Importing…')}
    </div>;
  }
  return (
    <div key={state} className={'squeeze ' + (done ? 'success' : 'working')} role="status">
      <Tube finished={done} />
      {done ? <div>your upload has been <br /><strong>successfully squeezed :)</strong></div>
        : <div>Squeezing…</div>}
    </div>
  );
}
