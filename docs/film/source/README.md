# Rebuild the film

From this directory, with Node.js, npm and FFmpeg installed, run

```sh
npm ci
npm run check
npm run render
```

The render writes `out/bloodwood.mp4` and `out/cover.png`. It decodes the
whole MP4 to check for errors. Review both files before replacing the
copies in the parent folder. Set `BROWSER_BIN` to use a local Chrome Headless
Shell or lower `JOBS` to reduce memory use.

The film runs at 1920 × 1080 and 60 fps. Each beat of the 144 BPM score
lasts 25 frames. The first full bar starts two frames into the timeline.

- [index.tsx](index.tsx) sets the scene timings, titles, transitions and cover.
- [Valley.tsx](Valley.tsx) draws the landscape and animates the seven accounts.
- [Console.tsx](Console.tsx) crops the [lab captures](public) and adds pointer movements and highlights.
- [score.m4a](score.m4a) contains the final stereo mix. The [render script](render.sh) copies it into the MP4 without re-encoding.

The project includes the captures and uses local DM Sans and IBM Plex Mono
fonts from the locked dependencies. It needs no running directory server.
