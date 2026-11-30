import React, { useEffect, useLayoutEffect, useRef, useState } from "react";
import styles from "./landing-page.module.css";
import heroImage from "../assets/hero-image.png";

const taglines = ["fast", "fun", "fluid", "native", "agentic", "best"];
const LAST = taglines.length - 1;

// Time per typed letter.
const TYPE_MS = 70;

// Pause before a word's first letter appears, after the stack has shifted.
const BEFORE_TYPE_MS = 500;

// How long a fully typed word sits in the spotlight before the stack shifts.
const AFTER_TYPE_MS = 500;

// How long to wait after the last word is typed before fading the older words,
// shrinking the underline, and recoloring it.
const SETTLE_MS = 1000;

// Geometry, in em of the word's own font size (all words share one size, so
// every pose lines up exactly with the others).
const STACK_BASE = 0.45; // lift of the first word that has left the spotlight
const STACK_STEP = 0.55; // extra lift for each older word
const STACK_SCALE = 0.65; // older words shrink to this size

const ACCENT = "#ff8c00";

// Room the stack needs above the line, in em: the top word's lift plus its height.
const STACK_ROOM_EM = STACK_BASE + STACK_STEP * LAST + 1;

// Below this width, words are typed and erased in place instead of stacking.
const COMPACT_QUERY = "(max-width: 829px)";

// Color for each word, parallel to taglines. "gradient" uses the CSS class.
const colors = ["#2563eb", "#dc2626", "#0047ab", "#000000", "gradient", ACCENT];

// Where a word belongs for a given depth: 0 is the spotlight, 1+ are older
// words stacked upward and fading out.
const poseFor = (depth, faded) => {
  if (depth === 0) {
    return { transform: "translateY(0em) scale(1)", opacity: 1 };
  }

  return {
    transform: `translateY(${-(STACK_BASE + STACK_STEP * depth)}em) scale(${STACK_SCALE})`,
    opacity: faded ? 0 : Math.max(0.1, 1 - 0.2 * depth),
  };
};

const Word = ({ text, depth, faded, color }) => {
  const gradient = color === "gradient";

  return (
    <span
      className={`${styles.word} ${gradient ? styles.gradient : ""}`}
      style={{
        ...poseFor(depth, faded),
        color: gradient ? undefined : color,
      }}
      aria-hidden={depth !== 0 || undefined}
    >
      {text}
    </span>
  );
};

export const LandingPage = () => {
  // Which word is in the spotlight, and how many of its letters are typed.
  const [current, setCurrent] = useState(0);
  const [typed, setTyped] = useState(0);
  const [settled, setSettled] = useState(false);
  const [atTop, setAtTop] = useState(true);
  const [shrunk, setShrunk] = useState(false);
  const [erasing, setErasing] = useState(false);
  const [compact, setCompact] = useState(
    () => window.matchMedia(COMPACT_QUERY).matches,
  );
  const [fitWidth, setFitWidth] = useState(null);
  const [tailShift, setTailShift] = useState(null);
  const [heights, setHeights] = useState(null);
  const swapperRef = useRef(null);
  const tailRef = useRef(null);
  const h1Ref = useRef(null);

  // Hero heights come from the heading's measured height, so they fit however
  // the text wraps. The unsettled height adds room for the stack above the line.
  useEffect(() => {
    const h1 = h1Ref.current;

    const measure = () => {
      const fontSize = parseFloat(getComputedStyle(h1).fontSize);
      const content = h1.offsetHeight;

      // Compact screens never show the stack, so they reserve no room for it.
      const room = window.matchMedia(COMPACT_QUERY).matches
        ? 0
        : fontSize * STACK_ROOM_EM;

      setHeights({ unsettled: content + room, settled: content });
    };

    measure();

    const observer = new ResizeObserver(measure);
    observer.observe(h1);
    window.addEventListener("resize", measure);

    return () => {
      observer.disconnect();
      window.removeEventListener("resize", measure);
    };
  }, []);

  const word = taglines[current];
  const done = current === LAST && typed === word.length;

  // Each word waits before its first letter, types one letter at a time, then
  // sits fully typed before the stack shifts and the next word begins.
  useEffect(() => {
    let timer;

    if (erasing) {
      // Compact screens: backspace the word, then type the next one after the pause.
      if (typed > 0) {
        timer = setTimeout(() => setTyped((value) => value - 1), TYPE_MS);
      } else {
        timer = setTimeout(() => {
          setErasing(false);
          setCurrent((value) => value + 1);
          setTyped(1);
        }, BEFORE_TYPE_MS);
      }
    } else if (typed === 0) {
      timer = setTimeout(() => setTyped(1), BEFORE_TYPE_MS);
    } else if (typed < word.length) {
      timer = setTimeout(() => setTyped((value) => value + 1), TYPE_MS);
    } else if (current < LAST) {
      timer = setTimeout(() => {
        if (compact) {
          setErasing(true);
        } else {
          setCurrent((value) => value + 1);
          setTyped(0);
        }
      }, AFTER_TYPE_MS);
    }

    return () => clearTimeout(timer);
  }, [current, typed, word, erasing, compact]);

  useEffect(() => {
    if (!done) return;

    const timer = setTimeout(() => setSettled(true), SETTLE_MS);

    return () => clearTimeout(timer);
  }, [done]);

  // Keep the compact layout in sync with the viewport width.
  useEffect(() => {
    const query = window.matchMedia(COMPACT_QUERY);
    const onChange = () => setCompact(query.matches);

    query.addEventListener("change", onChange);

    return () => query.removeEventListener("change", onChange);
  }, []);

  // Track whether the page is at the top. The hero only shrinks there, so the
  // animation keeps running while someone reads further down the page.
  useEffect(() => {
    const onScroll = () => setAtTop(window.scrollY < 10);

    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });

    return () => window.removeEventListener("scroll", onScroll);
  }, []);

  // Once settled and back at the top, shrink the hero. It stays shrunk after that.
  useEffect(() => {
    if (settled && atTop) setShrunk(true);
  }, [settled, atTop]);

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
      <div
        className={styles.hero}
        style={
          heights
            ? { height: `${shrunk ? heights.settled : heights.unsettled}px` }
            : undefined
        }
      >
        <h1 ref={h1Ref}>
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
            {taglines.slice(0, current + 1).map((text, index) => {
              const isSpotlight = index === current;

              // Compact screens show only the word being typed; no stack.
              if (compact && !isSpotlight) return null;

              return (
                <Word
                  key={index}
                  text={isSpotlight ? text.slice(0, typed) : text}
                  depth={current - index}
                  faded={settled}
                  color={colors[index]}
                />
              );
            })}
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
      <div className={styles.section}>
        <img src={heroImage} className={styles.screenshot} />
      </div>
      <div className={styles.dark}>
        <div>hi</div>
      </div>
    </div>
  );
};
