import React, {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
} from "react";
import styles from "./landing-page.module.css";

const taglines = ["fast", "fun", "fluid", "native", "agentic", "best"];

// How long each word sits in the spotlight before the stack moves.
const HOLD_MS = 1000;

// How long to wait after the last word arrives before fading the older words,
// shrinking the underline, and recoloring it.
const SETTLE_MS = 1000;

// Geometry, in em of the word's own font size (all words share one size, so
// every pose lines up exactly with the others).
const ENTER_RISE = 0.6; // new words start this far below the underline
const STACK_BASE = 0.45; // lift of the first word that has left the spotlight
const STACK_STEP = 0.55; // extra lift for each older word
const STACK_SCALE = 0.65; // older words shrink to this size

const ACCENT = "#ff8c00";

// Where a word belongs for a given depth:
//   -1 = about to enter from below
//    0 = the spotlight word
//   1+ = older words, stacked upward and fading out
const poseFor = (depth, faded) => {
  if (depth < 0) {
    return { transform: `translateY(${ENTER_RISE}em)`, opacity: 0 };
  }

  if (depth === 0) {
    return { transform: "translateY(0em) scale(1)", opacity: 1 };
  }

  return {
    transform: `translateY(${-(STACK_BASE + STACK_STEP * depth)}em) scale(${STACK_SCALE})`,
    opacity: faded ? 0 : Math.max(0.1, 1 - 0.2 * depth),
  };
};

const Word = ({ text, depth, faded }) => {
  const ref = useRef(null);
  const [mounted, setMounted] = useState(false);

  // A new word first paints in its entry pose, then is moved to its slot. The
  // forced style read makes the browser commit that pose before the change,
  // so the CSS transition actually runs.
  useLayoutEffect(() => {
    ref.current.getBoundingClientRect();
    setMounted(true);
  }, []);

  return (
    <span
      ref={ref}
      className={styles.word}
      style={poseFor(mounted ? depth : -1, faded)}
      aria-hidden={depth !== 0 || undefined}
    >
      {text}
    </span>
  );
};

export const LandingPage = () => {
  const [current, setCurrent] = useState(0);
  const [settled, setSettled] = useState(false);
  const [fitWidth, setFitWidth] = useState(null);
  const [tailShift, setTailShift] = useState(null);
  const swapperRef = useRef(null);
  const tailRef = useRef(null);

  const done = current === taglines.length - 1;

  useEffect(() => {
    if (done) return;

    const timer = setTimeout(() => setCurrent((value) => value + 1), HOLD_MS);

    return () => clearTimeout(timer);
  }, [current, done]);

  useEffect(() => {
    if (!done) return;

    const timer = setTimeout(() => setSettled(true), SETTLE_MS);

    return () => clearTimeout(timer);
  }, [done]);

  // Once settled, shrink the underline to exactly fit the last word. Measured in
  // em so it keeps tracking the font size at every breakpoint.
  useLayoutEffect(() => {
    if (!settled) return;

    const swapper = swapperRef.current;
    const tail = tailRef.current;
    const best = swapper.lastElementChild;
    const fontSize = parseFloat(getComputedStyle(swapper).fontSize);

    const swapperBox = swapper.getBoundingClientRect();
    const footprint = swapperBox.width;
    const fit = best.getBoundingClientRect().width;

    setFitWidth(`${fit / fontSize}em`);

    // Only slide the trailing word if it shares the swapper's line. On narrow
    // screens it wraps onto its own line, and that line should not move.
    const tailBox = tail.getBoundingClientRect();
    const sameLine = Math.abs(tailBox.top - swapperBox.top) < fontSize * 0.5;

    if (sameLine) {
      setTailShift(`${-(footprint - fit) / fontSize}em`);
    }
  }, [settled]);

  return (
    <div>
      <div className={styles.hero}>
        <h1>
          Scadifier is the{" "}
          {/* The swapper keeps a fixed footprint so the line wrapping never
              changes; only the underline inside it shrinks. */}
          <span ref={swapperRef} className={styles.swapper}>
            <span
              className={styles.rule}
              style={{
                width: fitWidth ?? undefined,
                borderBottomColor: settled ? ACCENT : undefined,
              }}
            />
            {taglines.slice(0, current + 1).map((word, index) => (
              <Word
                key={index}
                text={word}
                depth={current - index}
                faded={settled}
              />
            ))}
          </span>{" "}
          <span
            ref={tailRef}
            className={styles.tail}
            style={{
              transform: tailShift ? `translateX(${tailShift})` : undefined,
            }}
          >
            OpenSCAD
          </span>{" "}
          editor
        </h1>
      </div>
    </div>
  );
};
