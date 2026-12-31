import React from 'react';
import { Img, staticFile, useCurrentFrame } from 'remotion';

export const cream = '#fff0d6',
  ink = '#30151b',
  red = '#b3291d';
export const mono = '"IBM Plex Mono", monospace';
export const ease = (t: number) => {
  const x = Math.min(1, Math.max(0, t));
  return x * x * (3 - 2 * x);
};
const blend = (a: number, b: number, k: number) => a + (b - a) * k;

export function Brand({ dark = false, size = 46 }: { dark?: boolean; size?: number }) {
  return (
    <div
      style={{
        display: 'flex',
        alignItems: 'center',
        gap: size * 0.2,
        color: dark ? cream : ink,
        fontSize: size,
        fontWeight: 820,
        letterSpacing: '-.065em',
        lineHeight: 1,
      }}
    >
      <Img src={staticFile('icon.svg')} style={{ width: size * 1.22, height: size * 1.22 }} />
      Bloodwood
    </div>
  );
}

function Rings({ dark }: { dark: boolean }) {
  const f = useCurrentFrame();
  return (
    <svg
      width="1920"
      height="1080"
      style={{ position: 'absolute' }}
      fill="none"
      stroke={dark ? '#ff9967' : '#a24426'}
      opacity={dark ? 0.18 : 0.16}
    >
      <g transform={`translate(1410 503) rotate(${f * 0.016})`}>
        {Array.from({ length: 35 }, (_, i) => (
          <path
            key={i}
            strokeWidth={i % 5 === 0 ? 2 : 1}
            strokeDasharray={i % 6 === 0 ? '3 9' : undefined}
            d={Array.from({ length: 145 }, (_, j) => {
              const a = (j * Math.PI) / 72;
              const r =
                (56 + i * 24) *
                (1 +
                  0.034 * Math.sin(3 * a + i * 0.14) +
                  0.054 * Math.cos(5 * a) +
                  0.02 * Math.sin(8 * a - i * 0.25));
              return (j ? 'L' : 'M') + r * Math.cos(a) + ' ' + r * Math.sin(a);
            }).join('')}
          />
        ))}
      </g>
    </svg>
  );
}

type Point = [number, number];
type Box = [number, number, number, number];
type Action = { from: Point; to: Point; at: number; start: number };
function Pointer({ from, to, start, at }: { from: Point; to: Point; start: number; at: number }) {
  const f = useCurrentFrame(),
    k = ease((f - start) / (at - start - 5)),
    hit = ease((f - at) / 23);
  const x = blend(from[0], to[0], k),
    y = blend(from[1], to[1], k) - Math.sin(k * Math.PI) * 18;
  return (
    <g
      transform={`translate(${x} ${y})`}
      opacity={ease((f - start + 10) / 12) * (1 - ease((f - at - 15) / 17))}
    >
      <circle
        r={4 + hit * 28}
        stroke="#ec4026"
        fill="none"
        opacity={f < at ? 0 : 1 - hit}
        strokeWidth={2.5}
      />
      <path
        transform={`scale(${1 - 0.22 * Math.exp(-(((f - at) / 4) ** 2))})`}
        d="M0 0L3 23L9 17L14 27L19 24L14 15L23 14Z"
        fill="#29121b"
        stroke="white"
        strokeWidth="1.6"
        strokeLinejoin="round"
      />
    </g>
  );
}

// The lab captures are 2560 × 1440. Measurements here use a 1024 × 576 grid.
function Capture({
  shot,
  box,
  focus,
  actions = [],
  zoom = 1,
  wide = false,
  dialog = false,
}: {
  shot: string;
  box: Box;
  focus?: Box;
  actions?: Action[];
  zoom?: number;
  wide?: boolean;
  dialog?: boolean;
}) {
  const f = useCurrentFrame();
  const [x, y, w, h] = box,
    width = wide ? 1450 : 1040,
    height = (width * h) / w;
  const l = wide ? (1920 - width) / 2 : 784,
    top = wide ? 592 : 542;
  const entry = ease(f / 21);
  return (
    <div
      style={{
        position: 'absolute',
        left: l,
        top: top - height / 2,
        width,
        height,
        transform: `translateY(${(1 - entry) * 36}px) scale(${zoom * (0.972 + 0.028 * entry)})`,
        boxShadow: '0 36px 75px #28080638,0 7px 20px #24041420',
        borderRadius: dialog ? 26 : 22,
        overflow: 'hidden',
        background: '#fffcf9',
      }}
    >
      <Img
        src={staticFile(shot + '.png')}
        style={{
          position: 'absolute',
          width: (1024 * width) / w,
          height: (576 * width) / w,
          left: (-x * width) / w,
          top: (-y * width) / w,
        }}
      />
      <svg style={{ position: 'absolute', inset: 0 }} width={width} height={height} viewBox={box.join(' ')}>
        {focus && (
          <g opacity={ease((f - 24) / 22)}>
            <rect
              x={focus[0]}
              y={focus[1]}
              width={focus[2]}
              height={focus[3]}
              rx={4}
              fill="none"
              stroke="#dc4526"
              strokeWidth={1.4}
            />
            <path
              d={`M${x} ${y}h${w}v${h}h-${w}Z M${focus[0] - 1} ${focus[1] - 1}h${focus[2] + 2}v${focus[3] + 2}h-${focus[2] + 2}Z`}
              fillRule="evenodd"
              fill="#2b1120"
              opacity=".23"
            />
          </g>
        )}
        {actions.map((a) => (
          <Pointer key={a.at} {...a} />
        ))}
      </svg>
    </div>
  );
}

export function Console({ scene }: { scene: 'delete' | 'bin' | 'select' | 'confirm' | 'receipt' | 'check' }) {
  const f = useCurrentFrame();
  const dark = scene === 'delete' || scene === 'bin' || scene === 'confirm';
  const wide = scene === 'confirm';
  const accent = dark ? '#ff7953' : red;
  const zoom = 1 + 0.038 * ease(f / 193);
  const selected = f >= 274;
  const words = {
    delete: ['One folder.', 'Seven accounts.'],
    bin: ['Open the', 'recycle bin.'],
    select: f < 200 ? ['Find the', 'folder.'] : ['Select just', 'Engineering.'],
    confirm: ['The folder and all seven accounts.', ''],
    receipt: ['Eight objects', 'restored.'],
    check: ['Engineering', 'is back.'],
  }[scene];
  const t = scene === 'select' ? f % 200 : f;
  const label = {
    delete: 'People',
    bin: 'Bloodwood Console',
    select: 'Recycle bin',
    confirm: 'Restore',
    receipt: 'Recycle bin',
    check: 'People',
  }[scene];
  return (
    <>
      <div
        style={{
          position: 'absolute',
          inset: 0,
          background: dark
            ? 'linear-gradient(125deg,#220f17 30%,#74241f)'
            : 'linear-gradient(125deg,#fff4dd 26%,#ffc992)',
        }}
      />
      <Rings dark={dark} />
      {!wide && (
        <div style={{ position: 'absolute', left: 100, top: 73 }}>
          <Brand dark={dark} />
        </div>
      )}
      <div
        style={{
          position: 'absolute',
          left: wide ? 0 : 100,
          top: wide ? 88 : 390,
          width: wide ? 1920 : 690,
          textAlign: wide ? 'center' : 'left',
          color: dark ? cream : ink,
        }}
      >
        {!wide && (
          <div
            style={{
              fontFamily: mono,
              fontSize: 26,
              fontWeight: 500,
              letterSpacing: 2,
              textTransform: 'uppercase',
              marginBottom: 30,
              display: 'flex',
              alignItems: 'center',
              gap: 16,
            }}
          >
            <div style={{ background: accent, width: 38, height: 5 }} />
            {label}
          </div>
        )}
        {words.map((s, i) => {
          const k = ease((t - (i ? (scene === 'delete' ? 43 : 6) : 0)) / 18);
          return (
            <div
              key={i}
              style={{
                fontWeight: 790,
                fontSize: wide ? 79 : s.length > 13 ? 81 : 100,
                lineHeight: 1.04,
                letterSpacing: '-.064em',
                whiteSpace: 'nowrap',
                color: i ? accent : undefined,
                transform: `translateY(${(1 - k) * 24}px)`,
                opacity: k,
              }}
            >
              {s}
            </div>
          );
        })}
      </div>
      {scene === 'delete' && (
        <Capture
          shot="gone-c"
          box={[325, 216, 374, 144]}
          zoom={zoom}
          dialog
          actions={[{ start: 105, at: 187, from: [535, 338], to: [661, 334] }]}
        />
      )}
      {scene === 'bin' && (
        <Capture
          shot="gone-d"
          box={[0, 441, 343, 135]}
          zoom={zoom}
          focus={[7, 500, 73, 25]}
          actions={[{ start: 75, at: 188, from: [278, 467], to: [54, 515] }]}
        />
      )}
      {scene === 'select' && (
        <Capture
          shot={selected ? 'back-b' : 'back-a'}
          box={[190, 48, 398, 337]}
          zoom={1 + 0.036 * ease(f / 390)}
          focus={f >= 200 && !selected ? [197, 215, 147, 26] : undefined}
          actions={[
            { start: 203, at: 274, from: [408, 311], to: [215, 229] },
            { start: 318, at: 388, from: [224, 225], to: [285, 118] },
          ]}
        />
      )}
      {scene === 'confirm' && (
        <Capture
          shot="back-c"
          box={[325, 227, 374, 122]}
          wide
          dialog
          zoom={zoom}
          actions={[{ start: 90, at: 187, from: [484, 329], to: [655, 322] }]}
        />
      )}
      {scene === 'receipt' && (
        <Capture
          shot="back-d"
          box={[190, 502, 166, 51]}
          zoom={0.94 + 0.085 * ease(f / 100)}
          focus={[195, 523, 115, 27]}
        />
      )}
      {scene === 'check' && (
        <Capture shot="back-e" box={[190, 48, 333, 277]} zoom={zoom} focus={[196, 160, 177, 27]} />
      )}
      <div
        style={{
          position: 'absolute',
          left: 102,
          right: 102,
          bottom: 42,
          height: 3,
          background: dark ? '#ffdfc938' : '#53212233',
        }}
      >
        <div
          style={{
            height: 3,
            width:
              ((f +
                { delete: 202, bin: 602, select: 802, confirm: 1202, receipt: 1402, check: 1602 }[scene]) /
                2400) *
                100 +
              '%',
            background: accent,
          }}
        />
      </div>
    </>
  );
}
