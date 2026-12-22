import { useCallback, useEffect, useRef, useState } from "react";
import { SHOWCASE, nextSlide, showcaseCaption, type ShowcaseSlide } from "@/lib/facecard/showcase";

const AUTOPLAY_MS = 5200;

function prefersReducedMotion() {
  return (
    typeof window !== "undefined" && window.matchMedia?.("(prefers-reduced-motion: reduce)").matches
  );
}

/**
 * Swipeable before/after examples, one per kind of edit. Each slide sweeps its divider across
 * to reveal the edit; drag the handle to compare. Slides advance on their own until touched.
 */
export function Showcase() {
  const track = useRef<HTMLDivElement>(null);
  const [index, setIndex] = useState(0);
  const [touched, setTouched] = useState(false);

  // Follow the swipe: the slide most in view is the current one.
  useEffect(() => {
    const el = track.current;
    if (!el) return;
    const io = new IntersectionObserver(
      (entries) => {
        for (const e of entries)
          if (e.isIntersecting && e.intersectionRatio > 0.6)
            setIndex(Number((e.target as HTMLElement).dataset["index"]));
      },
      { root: el, threshold: [0.6] },
    );
    el.querySelectorAll("[data-index]").forEach((s) => io.observe(s));
    return () => io.disconnect();
  }, []);

  const goTo = useCallback((i: number, smooth = true) => {
    const el = track.current;
    if (!el) return;
    el.scrollTo({
      left: i * el.clientWidth,
      behavior: smooth && !prefersReducedMotion() ? "smooth" : "auto",
    });
  }, []);

  useEffect(() => {
    if (touched || prefersReducedMotion()) return;
    const t = setTimeout(() => goTo(nextSlide(index)), AUTOPLAY_MS);
    return () => clearTimeout(t);
  }, [index, touched, goTo]);

  const current = SHOWCASE[index] ?? SHOWCASE[0]!;
  const { title, option } = showcaseCaption(current);

  return (
    <section
      className="flex min-h-0 flex-1 flex-col"
      aria-roledescription="carousel"
      aria-label="Example edits"
    >
      <div
        ref={track}
        className="no-scrollbar flex min-h-0 flex-1 snap-x snap-mandatory overflow-x-auto overscroll-x-contain"
        onPointerDown={() => setTouched(true)}
        onWheel={() => setTouched(true)}
      >
        {SHOWCASE.map((s, i) => (
          <div
            key={s.after}
            data-index={i}
            className="flex h-full w-full shrink-0 snap-center items-center justify-center px-5"
            style={{ containerType: "inline-size" }}
            role="group"
            aria-roledescription="slide"
            aria-label={`${i + 1} of ${SHOWCASE.length}`}
            aria-hidden={i !== index}
          >
            <Compare slide={s} active={i === index} onTouch={() => setTouched(true)} />
          </div>
        ))}
      </div>

      <div className="flex shrink-0 items-center justify-between px-5 pt-3">
        <p className="min-w-0 truncate text-[17px] font-semibold">
          {title} <span className="font-normal text-[#6C6C70]">· {option}</span>
        </p>
        <div className="flex shrink-0 items-center" role="tablist" aria-label="Choose an example">
          {SHOWCASE.map((s, i) => (
            <button
              key={s.after}
              role="tab"
              aria-selected={i === index}
              aria-label={showcaseCaption(s).title}
              onClick={() => {
                setTouched(true);
                goTo(i);
              }}
              className="flex h-11 w-[18px] items-center justify-center"
            >
              <span
                className={`block h-[7px] rounded-full transition-all duration-300 ${
                  i === index ? "w-[18px] bg-black" : "w-[7px] bg-black/20"
                }`}
              />
            </button>
          ))}
        </div>
      </div>
    </section>
  );
}

/** One before/after card. The divider sweeps in when the slide becomes active. */
function Compare({
  slide,
  active,
  onTouch,
}: {
  slide: ShowcaseSlide;
  active: boolean;
  onTouch: () => void;
}) {
  const box = useRef<HTMLDivElement>(null);
  const [split, setSplit] = useState(1); // share of the width showing "before"
  const [dragging, setDragging] = useState(false);

  useEffect(() => {
    if (!active) {
      setSplit(1);
      return;
    }
    if (prefersReducedMotion()) {
      setSplit(0.5);
      return;
    }
    // Reveal the edit, then settle in the middle so both halves show.
    const a = setTimeout(() => setSplit(0.08), 350);
    const b = setTimeout(() => setSplit(0.5), 1700);
    return () => {
      clearTimeout(a);
      clearTimeout(b);
    };
  }, [active]);

  const moveTo = (clientX: number) => {
    const r = box.current?.getBoundingClientRect();
    if (!r) return;
    setSplit(Math.min(1, Math.max(0, (clientX - r.left) / r.width)));
  };

  const pct = `${(split * 100).toFixed(2)}%`;
  return (
    <div
      ref={box}
      className="relative aspect-[4/5] select-none overflow-hidden rounded-[24px] bg-[#E5E5EA] shadow-[0_8px_24px_rgba(0,0,0,0.08)]"
      style={{ height: "min(100%, 125cqw)" }}
    >
      <img
        src={slide.after}
        alt={`After: ${showcaseCaption(slide).option}`}
        className="absolute inset-0 size-full object-cover"
        draggable={false}
      />
      <img
        src={slide.before}
        alt="Before"
        className={`absolute inset-0 size-full object-cover ${dragging ? "" : "transition-[clip-path] duration-[1100ms] ease-[cubic-bezier(0.65,0,0.35,1)]"} motion-reduce:transition-none`}
        style={{ clipPath: `inset(0 calc(100% - ${pct}) 0 0)` }}
        draggable={false}
      />
      <span className="absolute left-3 top-3 rounded-full bg-black/45 px-2.5 py-1 text-[12px] font-semibold text-white backdrop-blur">
        Before
      </span>
      <span className="absolute right-3 top-3 rounded-full bg-white/85 px-2.5 py-1 text-[12px] font-semibold text-black backdrop-blur">
        After
      </span>
      {/* Divider: drag the handle to compare. */}
      <div
        className={`absolute inset-y-0 w-11 -translate-x-1/2 touch-none cursor-ew-resize ${dragging ? "" : "transition-[left] duration-[1100ms] ease-[cubic-bezier(0.65,0,0.35,1)]"} motion-reduce:transition-none`}
        style={{ left: pct }}
        role="slider"
        tabIndex={active ? 0 : -1}
        aria-label="Compare before and after"
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={Math.round(split * 100)}
        onKeyDown={(e) => {
          if (e.key === "ArrowLeft") setSplit((s) => Math.max(0, s - 0.05));
          if (e.key === "ArrowRight") setSplit((s) => Math.min(1, s + 0.05));
        }}
        onPointerDown={(e) => {
          e.stopPropagation();
          onTouch();
          setDragging(true);
          e.currentTarget.setPointerCapture(e.pointerId);
        }}
        onPointerMove={(e) => dragging && moveTo(e.clientX)}
        onPointerUp={() => setDragging(false)}
        onPointerCancel={() => setDragging(false)}
      >
        <div className="absolute inset-y-0 left-1/2 w-[2px] -translate-x-1/2 bg-white shadow-[0_0_6px_rgba(0,0,0,0.25)]" />
        <div className="absolute left-1/2 top-1/2 flex size-9 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full bg-white shadow-[0_2px_8px_rgba(0,0,0,0.2)]">
          <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden>
            <path
              d="M6.5 5 3 9l3.5 4M11.5 5 15 9l-3.5 4"
              fill="none"
              stroke="#000"
              strokeWidth="1.8"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
          </svg>
        </div>
      </div>
    </div>
  );
}
