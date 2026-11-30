import React, { useEffect, useRef, useState } from "react";
import styles from "./ai-demo.module.css";

// An illustration of the assistant working on a part: it builds, measures, fixes,
// finds what the fix upset, checks again,
// then asks what a vague request meant. Everything drawn comes from one number, `at`,
// so the bar beside the steps can be dragged to any moment.
const steps = [
  "You describe the part",
  "Builds a first version",
  "Measures wall thickness",
  "Insets holes, adds a brace",
  "Finds 0.5 mm above the brace",
  "Raises the hole and upright",
  "Verifies 3 mm clearances",
  "You ask for a change",
  "Asks for clarification",
  "You point at the edges",
  "Fillets both corners",
];
const END = steps.length;

// Time per step. Then the finished part stays up, everything leaves, and the bar
// travels back to the top just in time to start again. All but STEP_MS are in
// steps, like `at`.
const STEP_MS = 1100;
const HOLD = 3000 / STEP_MS;
const EXIT = 600 / STEP_MS;
const REWIND = 200 / STEP_MS;

const request =
  "A shelf bracket with screw holes. Keep it strong, with at least 3 mm around each hole.";

// The conversation, each line from the moment it appears. Lines from "you" are
// typed out over `typing` steps; "tool" lines are what the assistant is doing.
const chat = [
  { at: 0, from: "you", text: request, typing: 0.85 },
  { at: 1, from: "tool", text: "Wrote bracket.scad" },
  { at: 1.7, from: "tool", text: "Rendered a view" },
  { at: 2.1, from: "tool", text: "Measured wall thickness" },
  { at: 3, from: "tool", text: "Edited bracket.scad" },
  { at: 3.7, from: "tool", text: "Rendered a view" },
  { at: 4.1, from: "tool", text: "Measured around holes" },
  { at: 5, from: "tool", text: "Edited bracket.scad" },
  { at: 5.7, from: "tool", text: "Rendered a view" },
  { at: 6.1, from: "tool", text: "Measured wall thickness" },
  { at: 6.7, from: "it", text: "Done. Every hole has at least 3 mm." },
  { at: 7.1, from: "you", text: "Fillet the corners", typing: 0.5 },
  { at: 8.2, from: "it", text: "What corners do you want filleted?" },
  { at: 9.65, from: "you", text: "These edges", typing: 0.3 },
  { at: 10.15, from: "tool", text: "Edited bracket.scad" },
  { at: 10.6, from: "tool", text: "Rendered a view" },
  { at: 10.85, from: "it", text: "Filleted both corners." },
];
// When the assistant is busy.
const working = [
  [0.9, 6.7],
  [7.7, 8.2],
  [10, 10.85],
];

// How far `at` is from `start` to `end`, from 0 to 1, eased.
const ramp = (at, start, end) => {
  const t = Math.min(Math.max((at - start) / (end - start), 0), 1);
  return t * t * (3 - 2 * t);
};
const mix = (a, b, t) => a + (b - a) * t;

// The part, in millimeters, drawn in isometric view.
const SCALE = 6.5;
const WIDTH = 40;
const DEPTH = 24;
const BASE = 4;
// The upright's height, and its hole's: as first built, then once moved up.
const HEIGHT = [24, 27];
const HOLE_Z = [17, 19.5];
const RADIUS = 3;
// Of the two corners at the free end of the base.
const FILLET = 4;
const SCREWS = [6.5, 17.5];
const THIN_X = 36.4; // 0.6 mm from the edge
const FIXED_X = 34; // 3 mm from the edge

const project = ([x, y, z]) => [
  (x - y) * Math.cos(Math.PI / 6) * SCALE,
  ((x + y) / 2 - z) * SCALE,
];
const points = (list) => list.map((p) => project(p).join(",")).join(" ");
const ring = (at) =>
  Array.from({ length: 40 }, (_, i) => {
    const angle = (i / 40) * 2 * Math.PI;
    return at(Math.cos(angle), Math.sin(angle));
  });

// The floor the part stands on, drawn in the part's own coordinates so its edges
// fall on the lines. It runs well past the drawing, to fill the stage.
const CELL = 4;
const REACH = 50; // cells each way

const floor = (
  <path
    className={styles.floor}
    d={Array.from({ length: 2 * REACH + 1 }, (_, i) => {
      const line = (i - REACH) * CELL;
      const end = REACH * CELL;
      return [
        [
          [line, -end, 0],
          [line, end, 0],
        ],
        [
          [-end, line, 0],
          [end, line, 0],
        ],
      ]
        .map(([from, to]) => `M${project(from)}L${project(to)}`)
        .join("");
    }).join("")}
  />
);

// A box's three faces that can be seen.
const Box = ({ x = [0, 1], y = [0, 1], z = [0, 1] }) => (
  <>
    <polygon
      className={styles.front}
      points={points([
        [x[0], y[1], z[1]],
        [x[1], y[1], z[1]],
        [x[1], y[1], z[0]],
        [x[0], y[1], z[0]],
      ])}
    />
    <polygon
      className={styles.side}
      points={points([
        [x[1], y[0], z[1]],
        [x[1], y[1], z[1]],
        [x[1], y[1], z[0]],
        [x[1], y[0], z[0]],
      ])}
    />
    <polygon
      className={styles.top}
      points={points([
        [x[0], y[0], z[1]],
        [x[1], y[0], z[1]],
        [x[1], y[1], z[1]],
        [x[0], y[1], z[1]],
      ])}
    />
  </>
);

// Points around a quarter circle, from angle `start`, in radians.
const arc = (cx, cy, radius, start, sweep = Math.PI / 2) =>
  Array.from({ length: 9 }, (_, i) => {
    const angle = start + (sweep * i) / 8;
    return [cx + radius * Math.cos(angle), cy + radius * Math.sin(angle)];
  });

// The color of an upright face by the way it faces, between the box's two.
const shade = (angle) => {
  const t = Math.min(Math.max(angle / (Math.PI / 2), 0), 1);
  return `rgb(${mix(156, 185, t)} ${mix(136, 162, t)} ${mix(47, 60, t)})`;
};

// The base plate, its two far corners rounded by `fillet` millimeters.
const Base = ({ fillet }) => {
  const near = arc(WIDTH - fillet, DEPTH - fillet, fillet, 0);
  const far = arc(WIDTH - fillet, fillet, fillet, -Math.PI / 2);
  // The walls that can be seen, from the left round to where they turn away.
  const wall = [
    [0, DEPTH],
    ...[...near].reverse(),
    ...[...far].reverse().slice(0, 5),
  ];
  // Keyed by place in the list: square corners put several at one point.
  const upright = ([x, y], index) => (
    <polyline
      key={index}
      className={styles.edge}
      points={points([
        [x, y, BASE],
        [x, y, 0],
      ])}
    />
  );

  return (
    <>
      {wall.slice(1).map(([x, y], index) => {
        const [fromX, fromY] = wall[index];
        const color = shade(Math.atan2(x - fromX, fromY - y));

        return (
          <polygon
            key={index}
            style={{ fill: color, stroke: color, strokeWidth: 0.5 }}
            points={points([
              [fromX, fromY, BASE],
              [x, y, BASE],
              [x, y, 0],
              [fromX, fromY, 0],
            ])}
          />
        );
      })}
      <polyline
        className={styles.edge}
        points={points(wall.map(([x, y]) => [x, y, 0]))}
      />
      {[wall[0], near.at(-1), near[0], far.at(-1), far[4]].map(upright)}
      <polygon
        className={styles.top}
        points={points(
          [[0, 0], ...far, ...near, [0, DEPTH]].map(([x, y]) => [x, y, BASE]),
        )}
      />
    </>
  );
};

// The brace in the corner, grown by `size` from 0 to 1.
const Brace = ({ size }) => {
  if (!size) return null;
  const run = 4 + 16 * size;
  const rise = BASE + 9 * size;

  return (
    <>
      <polygon
        className={styles.side}
        points={points([
          [4, 13.5, BASE],
          [run, 13.5, BASE],
          [4, 13.5, rise],
        ])}
      />
      <polygon
        className={styles.top}
        points={points([
          [4, 10.5, rise],
          [4, 13.5, rise],
          [run, 13.5, BASE],
          [run, 10.5, BASE],
        ])}
      />
    </>
  );
};

const Part = ({ holeX, brace, rise, height, holeZ, fillet }) => (
  <g opacity={rise} transform={`translate(0 ${(1 - rise) * 24})`}>
    <Base fillet={fillet} />
    {SCREWS.map((y) => (
      <polygon
        key={y}
        className={styles.bore}
        points={points(
          ring((c, s) => [holeX + RADIUS * c, y + RADIUS * s, BASE]),
        )}
      />
    ))}
    <Box x={[0, 4]} y={[0, DEPTH]} z={[BASE, height]} />
    <polygon
      className={styles.bore}
      points={points(ring((c, s) => [4, 12 + 3.5 * c, holeZ + 3.5 * s]))}
    />
    <Brace size={brace} />
  </g>
);

// A line from a place on the part to a few words about it, in the clear space
// beside the part. `to` is where the line ends, in the drawing's own units.
const Note = ({ at, to, text, tone, opacity }) => {
  const [x, y] = project(at);

  return (
    <g className={`${styles.note} ${styles[tone]}`} opacity={opacity}>
      <circle cx={x} cy={y} r="4" />
      <line x1={x} y1={y} x2={to[0]} y2={to[1]} />
      {/* On the far side of the line's end from the part. */}
      <text x={to[0]} y={to[1] > y ? to[1] + 18 : to[1] - 8}>
        {text}
      </text>
    </g>
  );
};

// Where the pointer draws its loops: around each corner to be rounded.
const loops = [
  { at: project([WIDTH - 1, DEPTH - 1, BASE / 2]), start: 9.12, end: 9.42 },
  { at: project([WIDTH - 1, 1, BASE / 2]), start: 9.55, end: 9.85 },
];
const LOOP = 24;

const Pointing = ({ at }) => {
  const [first, second] = loops;
  const edge = ([x, y]) => [x + LOOP, y];
  // From off to one side, round the first, across, then round the second.
  const entry = ramp(at, 8.9, first.start);
  const crossing = ramp(at, first.end, second.start);
  const loop = at < second.start ? first : second;
  const turn = ramp(at, loop.start, loop.end) * 2 * Math.PI;
  let [x, y] = [
    loop.at[0] + LOOP * Math.cos(turn),
    loop.at[1] + LOOP * Math.sin(turn),
  ];
  if (at < first.start) {
    const [toX, toY] = edge(first.at);
    [x, y] = [mix(toX - 120, toX, entry), mix(toY - 90, toY, entry)];
  } else if (at > first.end && at < second.start) {
    const [fromX, fromY] = edge(first.at);
    const [toX, toY] = edge(second.at);
    [x, y] = [mix(fromX, toX, crossing), mix(fromY, toY, crossing)];
  }
  const fade = 1 - ramp(at, 10.15, 10.4);

  return (
    <g className={styles.pointing} opacity={fade}>
      {loops.map(({ at: [cx, cy], start, end }) => (
        <circle
          key={start}
          cx={cx}
          cy={cy}
          r={LOOP}
          pathLength="1"
          strokeDasharray="1"
          strokeDashoffset={1 - ramp(at, start, end)}
          opacity={at > start ? 1 : 0}
        />
      ))}
      {at > 8.9 && at < 10.15 && (
        <path
          className={styles.cursor}
          transform={`translate(${x} ${y})`}
          d="M0 0V22L6 17L10 26L15 24L11 15H18Z"
        />
      )}
    </g>
  );
};

const Chat = ({ at, opacity }) => (
  <div className={styles.chat} style={{ opacity }}>
    <div>
      {chat
        .filter((line) => at > line.at)
        .map((line) => {
          const count = line.typing
            ? Math.round(
                ramp(at, line.at, line.at + line.typing) * line.text.length,
              )
            : line.text.length;

          return (
            <p key={line.at} className={styles[line.from]}>
              {line.text.slice(0, count)}
              {/* The rest holds its place while being typed. */}
              <span>{line.text.slice(count)}</span>
            </p>
          );
        })}
      {working.some(([start, end]) => at > start && at < end) && (
        <p className={styles.working}>Working…</p>
      )}
    </div>
  </div>
);

// Plays `at` from 0 to END and round again, while it can be seen. `leaving` goes
// from 0 to 1 as the finished scene goes, and `bar` is where the progress bar is.
const usePlayback = (ref) => {
  const [reduced] = useState(
    () => window.matchMedia("(prefers-reduced-motion: reduce)").matches,
  );
  const [clock, setClock] = useState(reduced ? END : 0);
  const [visible, setVisible] = useState(false);
  const [held, setHeld] = useState(false);

  useEffect(() => {
    const observer = new IntersectionObserver(
      ([entry]) => setVisible(entry.isIntersecting),
      { threshold: 0.3 },
    );
    observer.observe(ref.current);
    return () => observer.disconnect();
  }, [ref]);

  const playing = visible && !held && !reduced;

  useEffect(() => {
    if (!playing) return;
    let frame;
    let last = performance.now();

    const tick = (now) => {
      const passed = Math.max(now - last, 0) / STEP_MS;
      last = now;
      setClock((value) => (value + passed) % (END + HOLD + EXIT));
      frame = requestAnimationFrame(tick);
    };

    frame = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(frame);
  }, [playing]);

  const at = Math.min(clock, END);
  const restart = END + HOLD + EXIT;

  return {
    at,
    leaving: ramp(clock, END + HOLD, restart),
    bar: mix(at, 0, ramp(clock, restart - REWIND, restart)),
    seek: setClock,
    setHeld,
  };
};

// The upright bar beside the steps: how far along things are, and a handle for
// going anywhere else. Playback waits while it is held or has the keyboard.
const Scrubber = ({ at, seek, setHeld }) => {
  const dragging = useRef(false);

  const clamp = (value) => Math.min(Math.max(value, 0), END);
  const seekTo = (event) => {
    const box = event.currentTarget.getBoundingClientRect();
    seek(clamp(((event.clientY - box.top) / box.height) * END));
  };
  const release = () => {
    dragging.current = false;
    setHeld(false);
  };
  const keys = {
    ArrowUp: -0.25,
    ArrowLeft: -0.25,
    ArrowDown: 0.25,
    ArrowRight: 0.25,
    Home: -END,
    End: END,
  };

  return (
    <div
      className={styles.scrubber}
      role="slider"
      tabIndex={0}
      aria-label="Animation progress"
      aria-orientation="vertical"
      aria-valuemin={0}
      aria-valuemax={100}
      aria-valuenow={Math.round((at / END) * 100)}
      onPointerDown={(event) => {
        event.preventDefault();
        event.currentTarget.setPointerCapture(event.pointerId);
        dragging.current = true;
        setHeld(true);
        seekTo(event);
      }}
      onPointerMove={(event) => dragging.current && seekTo(event)}
      onPointerUp={release}
      onPointerCancel={release}
      onKeyDown={(event) => {
        if (!(event.key in keys)) return;
        event.preventDefault();
        setHeld(true);
        seek(clamp(at + keys[event.key]));
      }}
      onBlur={release}
    >
      <div className={styles.track}>
        <div className={styles.fill} style={{ height: `${(at / END) * 100}%` }} />
        <div className={styles.handle} style={{ top: `${(at / END) * 100}%` }} />
      </div>
    </div>
  );
};

export const AiDemo = () => {
  const ref = useRef(null);
  const { at, leaving, bar, seek, setHeld } = usePlayback(ref);
  const step = Math.min(Math.floor(at), END - 1);

  const fix = ramp(at, 3, 3.7);
  const holeX = mix(THIN_X, FIXED_X, fix);
  const brace = ramp(at, 3.25, 3.95);
  const rise = ramp(at, 1, 1.7);
  const lift = ramp(at, 5.1, 5.7);
  const fillet = FILLET * ramp(at, 10.2, 10.7);
  const scan =
    at > 2 && at < 2.6
      ? ramp(at, 2, 2.6)
      : at > 6 && at < 6.5
        ? ramp(at, 6, 6.5)
        : null;
  const found = ramp(at, 2.45, 2.75) * (1 - ramp(at, 3, 3.2));
  const tight = ramp(at, 4.1, 4.35) * (1 - ramp(at, 5, 5.2));
  const passed = ramp(at, 6.4, 6.7) * (1 - ramp(at, 7, 7.25));

  return (
    <figure ref={ref} className={styles.demo}>
      <div className={styles.panel}>
        <Scrubber at={bar} seek={seek} setHeld={setHeld} />
        <ol className={styles.steps}>
          {steps.map((label, index) => (
            <li
              key={label}
              className={
                index === step ? styles.now : index < step ? styles.done : ""
              }
            >
              <button type="button" onClick={() => seek(index + 0.8)}>
                {label}
              </button>
            </li>
          ))}
        </ol>
      </div>
      <div className={styles.stage}>
        <Chat at={at} opacity={1 - leaving} />
        <svg
          viewBox="-180 -190 480 410"
          role="img"
          aria-label="A bracket is built, checked and fixed, then two corners are pointed at and rounded."
        >
          {floor}
          <g opacity={1 - leaving} transform={`translate(0 ${leaving * 24})`}>
            <Part
              holeX={holeX}
              brace={brace}
              rise={rise}
              height={mix(...HEIGHT, lift)}
              holeZ={mix(...HOLE_Z, lift)}
              fillet={fillet}
            />
          </g>
          {scan !== null && (
            <polyline
              className={styles.scan}
              points={points([
                [scan * WIDTH, 0, BASE],
                [scan * WIDTH, DEPTH, BASE],
              ])}
            />
          )}
          <Note
            at={[THIN_X + RADIUS + 0.3, 17.5, BASE]}
            to={[225, 195]}
            text="0.6 mm, too thin"
            tone="bad"
            opacity={found}
          />
          <Note
            at={[10, 12, 9]}
            to={[130, -30]}
            text="Needs a brace"
            tone="bad"
            opacity={found}
          />
          <Note
            at={[4, 12, 13.25]}
            to={[100, -100]}
            text="0.5 mm, too thin"
            tone="bad"
            opacity={tight}
          />
          <Note
            at={[4, 12, 14.5]}
            to={[100, -100]}
            text="3 mm ✓"
            tone="good"
            opacity={passed}
          />
          <Note
            at={[FIXED_X + RADIUS + 1.5, 17.5, BASE]}
            to={[225, 195]}
            text="3 mm ✓"
            tone="good"
            opacity={passed}
          />
          <Note
            at={[11, 12, 10]}
            to={[130, -30]}
            text="Braced ✓"
            tone="good"
            opacity={passed}
          />
          <Pointing at={at} />
        </svg>
      </div>
    </figure>
  );
};
