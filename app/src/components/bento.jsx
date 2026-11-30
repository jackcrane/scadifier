import React, { useLayoutEffect, useRef, useState } from "react";
import styles from "./bento.module.css";
import bentos from "../bentos.json";

const VIDEO = /\.(mp4|webm|mov|m4v)$/i;

// An image or video, chosen by file extension. It's sized from its own aspect
// ratio once that loads, so the border hugs it with no letterboxing.
const Media = ({ src }) => {
  const [ratio, setRatio] = useState(1);

  return (
    <div className={styles.media} style={{ "--ratio": ratio }}>
      {VIDEO.test(src) ? (
        <video
          src={src}
          muted
          autoPlay
          loop
          playsInline
          onLoadedMetadata={({ target }) =>
            setRatio(target.videoWidth / target.videoHeight)
          }
        />
      ) : (
        <img
          src={src}
          alt=""
          onLoad={({ target }) =>
            setRatio(target.naturalWidth / target.naturalHeight)
          }
        />
      )}
    </div>
  );
};

// Height of the fixed app header, which the pinned block has to clear.
const HEADER_HEIGHT = 56;

// Page scroll spent pinned before the grid starts to move.
const DEAD_SCROLL = 50;

// Share of the leftover window height that sits above the pinned block. 0 pins
// right under the header, 0.5 centers it.
const PIN_POSITION = 0.25;

// The heading and grid pin in place while the page scrolls, and that scrolling
// moves the grid sideways. The track is taller than the pinned block by exactly
// the dead space plus the grid's overflow, so normal scrolling resumes once the last box is in view.
export const Bento = ({ children }) => {
  const trackRef = useRef(null);
  const pinRef = useRef(null);
  const gridRef = useRef(null);

  useLayoutEffect(() => {
    const track = trackRef.current;
    const pin = pinRef.current;
    const grid = gridRef.current;
    let top = 0;

    const update = () => {
      // How far the page has scrolled since the block pinned. The browser
      // clamps scrollLeft to the grid's own range.
      grid.scrollLeft =
        top - track.getBoundingClientRect().top - DEAD_SCROLL;
    };

    const measure = () => {
      const height = pin.offsetHeight;
      const spare = window.innerHeight - HEADER_HEIGHT - height;

      // A little above center, below the header. If the window is too short for that, pin by
      // the bottom edge so the grid stays fully visible.
      top =
        spare > 0
          ? HEADER_HEIGHT + spare * PIN_POSITION
          : window.innerHeight - height;

      pin.style.top = `${top}px`;
      const overflow = grid.scrollWidth - grid.clientWidth;
      track.style.height = `${height + DEAD_SCROLL + overflow}px`;
      // Room below, so the page can scroll to the end of the track even when
      // little follows it. Only what the content after it doesn't already give,
      // so no gap opens up before the next section.
      const margin = parseFloat(track.style.marginBottom) || 0;
      const following =
        document.documentElement.scrollHeight -
        (track.getBoundingClientRect().bottom + window.scrollY) -
        margin;
      track.style.marginBottom = `${Math.max(0, window.innerHeight - top - height - following)}px`;
      update();
    };

    measure();

    const observer = new ResizeObserver(measure);
    observer.observe(pin);
    window.addEventListener("resize", measure);
    window.addEventListener("scroll", update, { passive: true });

    return () => {
      observer.disconnect();
      window.removeEventListener("resize", measure);
      window.removeEventListener("scroll", update);
    };
  }, []);

  return (
    <div ref={trackRef} className={styles.bento}>
      <div ref={pinRef} className={styles.pin}>
        <div className={styles.heading}>{children}</div>
        <div ref={gridRef} className={styles.grid}>
          {/* width and height are in grid cells: any width, height 1 or 2. */}
          {/* layout is "v" (media above text) or "h" (media right of text).
              image may also be a video file. */}
          {bentos.map((bento, index) => (
            <article
              key={index}
              className={`${styles.box} ${bento.layout === "h" ? styles.horizontal : ""}`}
              style={{
                gridColumn: `span ${bento.width}`,
                gridRow: `span ${bento.height}`,
              }}
            >
              {bento.image && <Media src={bento.image} />}
              <div className={styles.text}>
                <h2 className={styles.title}>{bento.title}</h2>
                <p className={styles.description}>{bento.description}</p>
              </div>
            </article>
          ))}
        </div>
      </div>
    </div>
  );
};
