import React from 'react';
import { useCurrentFrame } from 'remotion';

const ink = '#30151b';
const cream = '#fff0cf';
const range = (n: number) => Array.from({ length: n }, (_, i) => i);
const noise = (n: number) => (((Math.sin(n * 311.39 + 78.2) * 11381.56) % 1) + 1) % 1;
const up = (t: number) => 1 - Math.pow(1 - Math.min(1, Math.max(0, t)), 3);

// Seven branch tips, in the order the accounts return.
const tips = [
  [1080, 466],
  [1195, 305],
  [1320, 431],
  [1410, 188],
  [1545, 328],
  [1700, 263],
  [1770, 471],
];

function Leaves({ i, f, amount }: { i: number; f: number; amount: number }) {
  const [x, y] = tips[i];
  const tilt = ((i % 3) - 1) * 12 + 2 * Math.sin(f / 29 + i);
  return (
    <g transform={`translate(${x} ${y}) scale(${amount})`}>
      <g transform={`rotate(${tilt})`}>
        {range(16).map((j) => {
          const a = noise(i * 41 + j) * 315 - 164;
          const r = 53 + noise(j * 17 + i) * 37;
          return (
            <g
              key={j}
              transform={`rotate(${a}) translate(0 -${r * 0.74}) scale(${0.5 + noise(j + 3) * 0.6})`}
            >
              <path
                d="M0 24 Q-39 -27 10 -78 Q6 -39 0 24"
                fill={['#a32420', '#e54222', '#7c2020', '#ff7430'][j % 4]}
              />
              <path d="M-1 21 Q-5 -10 9 -72 Q0 -15 0 24" fill={ink} opacity=".38" />
            </g>
          );
        })}
      </g>
      <circle r="54" fill={ink} />
      <circle r="45" fill={cream} />
      <circle cy="-12" r="13" fill={ink} />
      <path d="M-25 22a25 19 0 0 1 50 0Z" fill={ink} />
    </g>
  );
}

function Tree({ f, mode }: { f: number; mode: 'loss' | 'return' | 'full' }) {
  return (
    <g fill={ink}>
      <path d="M1260 902Q1382 846 1370 745C1354 628 1411 593 1406 507Q1400 420 1431 364L1410 185L1449 363Q1430 441 1443 500Q1462 577 1437 677Q1429 740 1488 821L1599 870L1472 859L1535 913L1404 871L1366 924L1377 866Z" />
      <path d="M1410 714C1382 607 1294 620 1256 568L1182 517L1076 462L1188 495L1272 546C1327 584 1385 574 1426 622Z" />
      <path d="M1289 576Q1253 530 1257 476L1194 298L1272 469L1288 525L1320 431L1300 539L1336 586Z" />
      <path d="M1428 672Q1468 545 1559 505L1608 458L1699 260L1627 466L1769 469L1614 488L1570 533Q1473 589 1431 728Z" />
      <path d="M1575 509L1551 431L1544 327L1531 436L1551 517Z" />
      <path
        d="M1377 823Q1406 783 1390 714Q1374 637 1318 607Q1396 630 1409 733Q1413 770 1377 823M1422 641Q1451 559 1424 462Q1436 546 1422 641M1447 805L1419 757L1430 814L1491 844Z"
        fill="#7e3023"
      />
      {tips.map((_, i) => (
        <Leaves
          key={i}
          i={i}
          f={f}
          amount={
            mode === 'full'
              ? 1
              : mode === 'return'
                ? up((f - 10 - i * 12) / 24)
                : 1 - up((f - 6 - i * 10) / 25)
          }
        />
      ))}
      {mode === 'loss' &&
        tips.map(([x, y], i) => {
          const t = Math.max(0, f - 6 - i * 10);
          return (
            <path
              key={i}
              transform={`translate(${x - t * 2 + 32 * Math.sin(t / 15)} ${y + t * t * 0.045}) rotate(${t * 3})`}
              d="M0 0Q-34 -17 -9 -68Q-6 -40 0 0"
              fill="#fb5325"
              opacity={Math.min(1, t / 8)}
            />
          );
        })}
    </g>
  );
}

export function Valley({ mode = 'full' }: { mode?: 'loss' | 'return' | 'full' }) {
  const f = useCurrentFrame();
  const night = mode === 'loss';
  const lift = mode === 'return' ? 200 * (1 - up(f / 128)) : 0;
  const drift = f * 0.09;
  return (
    <svg width="1920" height="1080" viewBox="0 0 1920 1080" style={{ position: 'absolute' }}>
      <defs>
        <linearGradient id="sky" x2="0" y2="1">
          <stop stopColor={night ? '#29151e' : '#fff3d8'} />
          <stop offset=".7" stopColor={night ? '#a32a24' : '#ffd08e'} />
        </linearGradient>
        <linearGradient id="sun" x2="0" y2="1">
          <stop stopColor={night ? '#f5603d' : '#ff7835'} />
          <stop offset="1" stopColor="#ea3020" />
        </linearGradient>
        <g id="gum">
          <path d="M0 0l4-39-18-25 19 17 1-43 5 28 19-19-19 27-2 29 6 25M-36-63l-7-8 3-8 20-6 9 4 2 11-11 9ZM-18-95l4-10 21-4 14 4 8 13-22 6-11-2ZM17-73l-3-8 13-6 22-1 10 6-3 6-21 5Z" />
        </g>
      </defs>
      <rect width="1920" height="1080" fill="url(#sky)" />
      <g transform={`translate(1410 ${490 + lift + drift * 0.3})`}>
        <circle r="403" fill="url(#sun)" />
        {[413, 422, 445, 489, 549].map((r) => (
          <circle
            key={r}
            r={r}
            fill="none"
            stroke={night ? cream : '#da5b2a'}
            strokeWidth="1.5"
            opacity=".22"
            strokeDasharray={r === 445 ? '2 9' : undefined}
          />
        ))}
      </g>
      {range(23).map((i) => (
        <path
          key={i}
          transform={`translate(${915 + noise(i) * 1020 + drift * (1 + (i % 3))} ${106 + noise(i * 7) * 564})`}
          d={`M0 0h${32 + noise(i + 4) * 150}l-23 4H-40Z`}
          fill={cream}
          opacity=".35"
        />
      ))}
      <g transform={`translate(${-drift * 0.24} 0)`}>
        <path
          fill="#f3874c"
          d="M0 668L178 626L243 636L341 624L522 685L740 627L833 632L919 585L982 579L1097 634L1242 683L1510 580L1734 644L1890 545L2030 532V930H0Z"
        />
        <path
          fill="#d55632"
          d="M0 682L143 657L293 706L457 676L566 699L662 681L802 716L878 695L1023 666L1112 694L1212 684L1522 732L1801 625L2040 648V916H0Z"
        />
        <path
          fill="#a13529"
          d="M0 729L240 744L376 714L690 774L863 726L939 739L1094 702L1310 735L1692 678L1838 722L2010 692V886H0Z"
        />
        {range(105).map((i) => (
          <use
            key={i}
            href="#gum"
            fill="#a13529"
            transform={`translate(${i * 20} ${755 + 12 * Math.sin(i * 0.37)}) scale(${0.23 + noise(i) * 0.28})`}
          />
        ))}
      </g>
      <path fill="#ff9750" d="M0 775H1920V1080H0Z" />
      {range(84).map((i) => (
        <rect
          key={i}
          x={noise(i * 3) * 1670 + Math.sin(f / 38 + i) * 30}
          y={782 + noise(i * 8) * 295}
          width={14 + noise(i) * 145}
          height={2 + (i % 5)}
          fill={i % 3 ? '#e85426' : cream}
          opacity=".8"
        />
      ))}
      <path
        fill="#6b2224"
        d="M0 710Q260 739 472 800L748 825L555 846H0ZM1920 670L1540 750L974 819L1920 864Z"
      />
      <g transform={`translate(${-drift * 0.6} 0)`} fill="#6b2224">
        {range(17).map((i) => (
          <use
            key={i}
            href="#gum"
            transform={`translate(${i * 30} ${755 + i * 4}) scale(${1.3 - i * 0.055 + noise(i) * 0.27})`}
          />
        ))}
      </g>
      <Tree f={f} mode={mode} />
      <path
        fill={ink}
        d="M0 816L168 851L280 888L540 917L668 943L411 956L0 941ZM0 952L255 973L546 1036L725 1080H0ZM1920 689Q1772 716 1634 784L1410 815L1111 886L995 902L1276 942L864 992L710 1080H1920Z"
      />
      {range(60).map((i) => {
        const x = 1090 + noise(i) * 900,
          y = 902 - (x - 1090) * 0.19 + 15 * Math.sin(i * 7);
        return (
          <path
            key={i}
            d="M0 14Q-7 -14 -31 -35Q-9 -28 0 -9L-3 -58L8 -11Q20 -38 47 -44L11 12Z"
            transform={`translate(${x} ${y}) scale(${0.4 + noise(i + 58)}) rotate(${Math.sin(i + f / 43) * 7})`}
            fill={ink}
          />
        );
      })}
      {range(21).map((i) => (
        <use
          href="#gum"
          key={i}
          fill={ink}
          transform={`translate(${1830 + i * 14} ${770 - i * 3}) scale(${0.9 + noise(i) * 0.9})`}
        />
      ))}
      {range(42).map((i) => (
        <path
          key={i}
          transform={`translate(${1280 + noise(i) * 700} ${933 + noise(i * 3) * 175}) rotate(${-80 + noise(i * 13) * 125 + 4 * Math.sin(f / 32 + i)}) scale(${0.5 + noise(i)})`}
          fill={i % 3 ? '#532026' : '#843024'}
          d="M0 0Q-48 -32 -13 -103Q-13 -48 0 0"
        />
      ))}
      {[0, 1, 2, 3, 4].map((i) => (
        <g
          key={i}
          transform={`translate(${644 + i * 59 + f * 0.45} ${139 + Math.sin(i * 1.4) * 30 - f * 0.09}) scale(${0.64 + noise(i) * 0.54} ${0.72 + Math.sin(f / 11 + i) * 0.35})`}
        >
          <path d="M-30-10Q-14-13 0 1Q12-10 29-6Q11-4 0 10Q-12-4-30-10" fill={night ? cream : ink} />
        </g>
      ))}
    </svg>
  );
}
