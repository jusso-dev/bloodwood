import React from 'react';
import { AbsoluteFill, Composition, Sequence, Still, registerRoot, useCurrentFrame } from 'remotion';
import '@fontsource-variable/dm-sans';
import '@fontsource/ibm-plex-mono/latin-500.css';
import { Brand, Console, cream, ease, ink, mono, red } from './Console';
import { Valley } from './Valley';

function Landscape({ mode }: { mode: 'full' | 'loss' | 'return' }) {
  const f = useCurrentFrame();
  const night = mode === 'loss',
    end = mode === 'return' && f >= 300;
  const lines = {
    full: ['Someone deleted', 'Engineering.'],
    loss: ['The whole team.', 'Gone.'],
    return: ['One restore.', 'The whole team.'],
  }[mode];
  const t = end ? f - 300 : f;
  return (
    <>
      <Valley mode={mode} />
      {!end && (
        <div style={{ position: 'absolute', top: 72, left: 98 }}>
          <Brand dark={night} />
        </div>
      )}
      {end ? (
        <div
          style={{
            position: 'absolute',
            left: 98,
            top: 171,
            color: ink,
            transform: `translateY(${25 * (1 - ease(t / 22))}px)`,
          }}
        >
          <Brand size={125} />
          <div
            style={{
              marginTop: 26,
              fontSize: 56,
              letterSpacing: '-.045em',
              lineHeight: 1.06,
              fontWeight: 680,
              opacity: ease((t - 6) / 18),
            }}
          >
            An open-source alternative
            <br />
            to Active Directory.
          </div>
          <div
            style={{
              marginTop: 29,
              fontFamily: mono,
              fontWeight: 500,
              fontSize: 32,
              color: red,
              opacity: ease((t - 13) / 18),
            }}
          >
            github.com/jusso-dev/bloodwood
          </div>
          <div style={{ marginTop: 14, fontSize: 34, fontWeight: 720, opacity: ease((t - 18) / 18) }}>
            For labs only.
          </div>
        </div>
      ) : (
        <div
          style={{
            position: 'absolute',
            top: 281,
            left: 96,
            opacity: mode === 'return' ? 1 - ease((f - 283) / 17) : 1,
          }}
        >
          {lines.map((s, i) => {
            const k = i ? ease((f - (night ? 73 : mode === 'return' ? 39 : 8)) / 21) : 1;
            return (
              <div
                key={i}
                style={{
                  fontSize: s.length > 13 ? 104 : 139,
                  letterSpacing: '-.069em',
                  lineHeight: 1.01,
                  fontWeight: 835,
                  color: i ? (night ? '#ff9b72' : red) : night ? cream : ink,
                  opacity: k,
                  transform: `translateY(${(1 - k) * 35}px)`,
                }}
              >
                {s}
              </div>
            );
          })}
        </div>
      )}
    </>
  );
}

function Cut() {
  const f = useCurrentFrame();
  const beat = [602, 1202, 1802].find((c) => Math.abs(c - f) < 15);
  if (!beat) return null;
  const k = (f - beat + 15) / 30;
  return (
    <div
      style={{
        position: 'absolute',
        inset: 0,
        background: '#ed4a28',
        clipPath: `polygon(${-16 + 116 * ease((k - 0.5) * 2)}% 0, ${-2 + 118 * ease(k * 2)}% 0, ${-16 + 118 * ease(k * 2)}% 100%, ${-30 + 130 * ease((k - 0.5) * 2)}% 100%)`,
      }}
    />
  );
}

const base: React.CSSProperties = {
  fontFamily: '"DM Sans Variable",sans-serif',
  overflow: 'hidden',
  backgroundColor: cream,
};
function Film() {
  return (
    <AbsoluteFill style={base}>
      <Sequence name="The missing department" durationInFrames={202}>
        <Landscape mode="full" />
      </Sequence>
      <Sequence from={202} durationInFrames={200} name="Delete">
        <Console scene="delete" />
      </Sequence>
      <Sequence from={402} durationInFrames={200} name="Seven accounts">
        <Landscape mode="loss" />
      </Sequence>
      <Sequence from={602} durationInFrames={200} name="Open the bin">
        <Console scene="bin" />
      </Sequence>
      <Sequence from={802} durationInFrames={400} name="Select Engineering">
        <Console scene="select" />
      </Sequence>
      <Sequence from={1202} durationInFrames={200} name="Confirm">
        <Console scene="confirm" />
      </Sequence>
      <Sequence from={1402} durationInFrames={200} name="Check the count">
        <Console scene="receipt" />
      </Sequence>
      <Sequence from={1602} durationInFrames={200} name="Back in People">
        <Console scene="check" />
      </Sequence>
      <Sequence from={1802} durationInFrames={598} name="The whole team">
        <Landscape mode="return" />
      </Sequence>
      <Cut />
    </AbsoluteFill>
  );
}

const Cover = () => (
  <AbsoluteFill style={base}>
    <Sequence from={-102}>
      <Landscape mode="full" />
    </Sequence>
  </AbsoluteFill>
);
registerRoot(() => (
  <>
    <Composition
      id="Bloodwood"
      width={1920}
      height={1080}
      fps={60}
      durationInFrames={2400}
      component={Film}
    />
    <Still id="Cover" width={1920} height={1080} component={Cover} />
  </>
));
