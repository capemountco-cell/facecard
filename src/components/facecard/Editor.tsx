import { Link, useNavigate } from "@tanstack/react-router";
import {
  Aperture,
  ArrowLeftRight,
  Crop,
  Eraser,
  Eye,
  Glasses,
  Hourglass,
  Loader2,
  Palette,
  Redo2,
  Scissors,
  SlidersHorizontal,
  Smile,
  Sparkles,
  SquareUser,
  Undo2,
  UserRound,
  Wind,
  X,
  Drama,
  Focus,
  type LucideIcon,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  ADJUSTMENTS,
  TOOLS,
  labelForTile,
  optionsFor,
  previewURL,
  type AdjustKey,
  type BlurName,
  type CropName,
  type FilterName,
  type GlowName,
  type Tool,
  type ToolId,
} from "@/lib/facecard/catalog";
import { aiEdit } from "@/lib/facecard/ai";
import { files, type EditProject } from "@/lib/facecard/edits";
import {
  ZERO_ADJUST,
  applyAdjustments,
  applyBlur,
  applyCrop,
  applyFilter,
  applyGlow,
  draw,
  fitAIResult,
  fromBase64,
  isIdentity,
  loadBitmap,
  toBase64JPEG,
  type Adjustments,
  type Bitmap,
} from "@/lib/facecard/imaging";
import { canShareFiles, download, saveVersion, share } from "@/lib/facecard/projects";
import { store } from "@/lib/facecard/store";
import { Toast, useToast } from "./Shell";

const ICONS: Record<ToolId, LucideIcon> = {
  hairColors: Palette,
  hairstyles: Scissors,
  beards: UserRound,
  smiles: Smile,
  emotions: Drama,
  age: Hourglass,
  gender: ArrowLeftRight,
  glasses: Glasses,
  eyeColors: Eye,
  headshots: SquareUser,
  hair: Wind,
  remover: Eraser,
  filters: Aperture,
  adjustments: SlidersHorizontal,
  glow: Sparkles,
  blur: Focus,
  crop: Crop,
};

const PREVIEW_EDGE = 1280;
const HISTORY_LIMIT = 15;

type Canvas = HTMLCanvasElement;

/** Applies an in-browser tool to an image. */
function render(
  tool: ToolId,
  option: string | null,
  src: Bitmap,
  strength: number,
  adjust: Adjustments,
): Canvas {
  switch (tool) {
    case "filters":
      return option ? applyFilter(src, option as FilterName, strength) : draw(src);
    case "glow":
      return option ? applyGlow(src, option as GlowName, strength) : draw(src);
    case "blur":
      return option ? applyBlur(src, option as BlurName, strength) : draw(src);
    case "crop":
      return option ? applyCrop(src, option as CropName) : draw(src);
    case "adjustments":
      return applyAdjustments(src, adjust);
    default:
      return draw(src);
  }
}

export function Editor({ id, next }: { id: string; next: string[] }) {
  const navigate = useNavigate();
  const toast = useToast();
  const [project, setProject] = useState<EditProject | null>(null);
  const [missing, setMissing] = useState(false);
  const [original, setOriginal] = useState<Canvas | null>(null);
  const [history, setHistory] = useState<Canvas[]>([]);
  const [index, setIndex] = useState(0);
  const [tool, setTool] = useState<Tool | null>(null);
  const [option, setOption] = useState<string | null>(null);
  const [strength, setStrength] = useState(1);
  const [adjust, setAdjust] = useState<Adjustments>(ZERO_ADJUST);
  const [adjustKey, setAdjustKey] = useState<AdjustKey>("Brightness");
  const [preview, setPreview] = useState<Canvas | null>(null);
  const [aiResults, setAIResults] = useState<Record<string, Canvas>>({});
  const [aiJob, setAIJob] = useState<{ option: string; abort: AbortController } | null>(null);
  const [holding, setHolding] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);
  const projectRef = useRef<EditProject | null>(null);
  projectRef.current = project;
  const optionRef = useRef<string | null>(null);
  optionRef.current = option;

  const current = history[index] ?? null;
  const small = useMemo(() => (current ? draw(current, PREVIEW_EDGE) : null), [current]);

  // Load the project and its images.
  useEffect(() => {
    let alive = true;
    (async () => {
      const p = await store.getProject(id);
      if (!p) return alive && setMissing(true);
      const f = files(p);
      const [ob, cb] = await Promise.all([store.getFile(f.original), store.getFile(f.current)]);
      if (!ob) return alive && setMissing(true);
      const o = draw(await loadBitmap(ob));
      const c = cb ? draw(await loadBitmap(cb)) : o;
      if (!alive) return;
      setProject(p);
      setOriginal(o);
      setHistory([c]);
      setIndex(0);
    })().catch(() => alive && setMissing(true));
    return () => {
      alive = false;
    };
  }, [id]);

  // Live preview for in-browser tools, computed on a smaller copy.
  useEffect(() => {
    if (!tool || tool.ai || !small) return;
    if (tool.id === "adjustments" ? isIdentity(adjust) : !option) {
      setPreview(null);
      return;
    }
    const t = setTimeout(() => setPreview(render(tool.id, option, small, strength, adjust)), 16);
    return () => clearTimeout(t);
  }, [tool, option, strength, adjust, small]);

  const optionThumbs = useMemo(() => {
    if (!tool || tool.ai || !current || tool.id === "adjustments" || tool.id === "crop") return {};
    const tiny = draw(current, 200);
    const out: Record<string, string> = {};
    for (const o of optionsFor(tool.id))
      out[o] = render(tool.id, o, tiny, 1, ZERO_ADJUST).toDataURL("image/jpeg", 0.8);
    return out;
  }, [tool, current]);

  const close = useCallback(() => {
    if (next.length) {
      navigate({
        to: "/edit/$id",
        params: { id: next[0]! },
        search: { next: next.slice(1).join(",") },
      });
      return;
    }
    const edited = (projectRef.current?.appliedTools.length ?? 0) > 0;
    navigate({ to: edited ? "/edits" : "/" });
  }, [navigate, next]);

  function openTool(t: Tool) {
    setTool(t);
    setOption(null);
    setStrength(1);
    setAdjust(ZERO_ADJUST);
    setAdjustKey("Brightness");
    setPreview(null);
    setAIResults({});
  }

  function closeTool() {
    aiJob?.abort.abort();
    setAIJob(null);
    setTool(null);
    setOption(null);
    setPreview(null);
    setAIResults({});
  }

  async function pickAI(effect: ToolId, name: string) {
    if (!current) return;
    setOption(name);
    if (aiResults[name]) {
      setPreview(aiResults[name]);
      return;
    }
    aiJob?.abort.abort();
    const abort = new AbortController();
    setAIJob({ option: name, abort });
    setPreview(null);
    try {
      const jpeg = await toBase64JPEG(current, 1024);
      const b64 = await aiEdit(jpeg, current.width, current.height, effect, name, abort.signal);
      const bmp = await fromBase64(b64);
      const fitted = fitAIResult(bmp, current.width, current.height);
      bmp.close();
      setAIResults((r) => ({ ...r, [name]: fitted }));
      if (optionRef.current === name) setPreview(fitted);
      toast.show(`${name} ready`);
    } catch (e) {
      if ((e as Error).name === "AbortError") return;
      toast.show((e as Error).message);
      if (optionRef.current === name) setOption(null);
    } finally {
      setAIJob((j) => (j?.abort === abort ? null : j));
    }
  }

  async function commit(image: Canvas, record?: { tool: string; option: string | null }) {
    if (!projectRef.current) return;
    const p = await saveVersion(projectRef.current, image, record);
    setProject(p);
  }

  async function apply() {
    if (!tool || !current) return;
    let full: Canvas | null = null;
    if (tool.ai) full = option ? (aiResults[option] ?? null) : null;
    else if (tool.id === "adjustments" ? !isIdentity(adjust) : option) {
      setBusy("Applying…");
      await new Promise((r) => setTimeout(r, 20));
      full = render(tool.id, option, current, strength, adjust);
    }
    if (full) {
      const h = [...history.slice(0, index + 1), full].slice(-HISTORY_LIMIT);
      setHistory(h);
      setIndex(h.length - 1);
      await commit(full, { tool: tool.title, option: labelForTile(tool.id, option) });
    }
    setBusy(null);
    closeTool();
  }

  async function step(delta: number) {
    const i = index + delta;
    if (i < 0 || i >= history.length) return;
    const image = history[i];
    if (!image) return;
    setIndex(i);
    await commit(image);
  }

  async function savePhoto() {
    if (!project) return;
    if (tool) await apply();
    const p = (await store.getProject(project.id)) ?? project;
    try {
      if (canShareFiles()) await share([p]);
      else await download([p]);
      const saved = await store.getProject(p.id);
      if (saved) setProject(saved);
      toast.show("Saved");
    } catch (e) {
      toast.show((e as Error).message);
    }
  }

  if (missing) {
    return (
      <div className="facecard flex min-h-dvh flex-col items-center justify-center gap-3 p-6 text-center">
        <p className="text-[17px] font-semibold">This photo isn't here anymore</p>
        <p className="text-[15px] text-[#6C6C70]">
          It may have been deleted, or it was opened in another browser.
        </p>
        <Link
          to="/"
          className="min-h-11 rounded-full bg-black px-5 py-3 text-[15px] font-semibold text-white"
        >
          Back to Photos
        </Link>
      </div>
    );
  }

  const shown = holding ? (tool ? current : original) : (preview ?? small ?? current);
  const hasChange =
    tool &&
    (tool.ai
      ? !!(option && aiResults[option])
      : tool.id === "adjustments"
        ? !isIdentity(adjust)
        : !!option);
  const holdProps = {
    onPointerDown: () => setHolding(true),
    onPointerUp: () => setHolding(false),
    onPointerLeave: () => setHolding(false),
    onPointerCancel: () => setHolding(false),
    onContextMenu: (e: React.MouseEvent) => e.preventDefault(),
  };

  return (
    <div className="facecard fixed inset-0 flex flex-col">
      <header
        className="mx-auto flex w-full max-w-3xl items-center gap-2 px-3"
        style={{ paddingTop: "max(10px, env(safe-area-inset-top))", paddingBottom: 8 }}
      >
        {tool ? (
          <>
            <button
              className="min-h-11 rounded-full bg-white px-4 text-[15px] font-semibold"
              onClick={closeTool}
            >
              Cancel
            </button>
            <h1 className="flex-1 text-center text-[17px] font-semibold">{tool.title}</h1>
            <button
              className="min-h-11 rounded-full bg-black px-5 text-[15px] font-semibold text-white disabled:opacity-40"
              onClick={apply}
              disabled={!hasChange}
            >
              Apply
            </button>
          </>
        ) : (
          <>
            <button
              className="flex size-11 items-center justify-center rounded-full bg-white"
              onClick={close}
              aria-label={next.length ? "Next photo" : "Close"}
            >
              <X className="size-5" aria-hidden />
            </button>
            <div className="flex flex-1 justify-center gap-2">
              <button
                className="flex size-11 items-center justify-center rounded-full bg-white disabled:opacity-35"
                onClick={() => step(-1)}
                disabled={index === 0}
                aria-label="Undo"
              >
                <Undo2 className="size-5" aria-hidden />
              </button>
              <button
                className="flex size-11 items-center justify-center rounded-full bg-white disabled:opacity-35"
                onClick={() => step(1)}
                disabled={index >= history.length - 1}
                aria-label="Redo"
              >
                <Redo2 className="size-5" aria-hidden />
              </button>
            </div>
            <button
              className="min-h-11 rounded-full bg-black px-5 text-[15px] font-semibold text-white disabled:opacity-40"
              onClick={savePhoto}
              disabled={!current}
            >
              Save
            </button>
          </>
        )}
      </header>

      <div
        className="relative min-h-0 flex-1 select-none"
        {...holdProps}
        style={{ touchAction: "none" }}
      >
        <div className="absolute inset-0 flex items-center justify-center p-3">
          {shown ? (
            <PhotoCanvas image={shown} />
          ) : (
            <Loader2 className="size-8 animate-spin text-[#8E8E93]" aria-label="Loading photo" />
          )}
        </div>
        {aiJob && (
          <div
            className="absolute inset-x-0 bottom-4 flex justify-center"
            role="status"
            aria-live="polite"
          >
            <div className="flex items-center gap-3 rounded-full bg-black/80 py-2 pl-4 pr-2 text-white">
              <Loader2 className="size-4 animate-spin" aria-hidden />
              <span className="text-[14px] font-semibold">Making {aiJob.option}… about 20 s</span>
              <button
                className="min-h-9 rounded-full bg-white/20 px-3 text-[13px] font-semibold"
                onPointerDown={(e) => e.stopPropagation()}
                onClick={() => {
                  aiJob.abort.abort();
                  setAIJob(null);
                  setOption(null);
                }}
              >
                Stop
              </button>
            </div>
          </div>
        )}
        {holding && (
          <span className="absolute left-1/2 top-4 -translate-x-1/2 rounded-full bg-black/70 px-3 py-1 text-[12px] font-semibold text-white">
            {tool ? "Before this tool" : "Original"}
          </span>
        )}
      </div>

      <div
        className="mx-auto w-full max-w-3xl rounded-t-3xl bg-white pt-3"
        style={{ paddingBottom: "max(10px, env(safe-area-inset-bottom))" }}
      >
        {!tool ? (
          <>
            <p className="px-4 pb-1 text-center text-[12px] text-[#6C6C70]">
              Press and hold the photo to compare
            </p>
            <div
              className="no-scrollbar flex gap-1 overflow-x-auto px-2 pb-1"
              role="toolbar"
              aria-label="Tools"
            >
              {TOOLS.map((t) => {
                const Icon = ICONS[t.id];
                return (
                  <button
                    key={t.id}
                    onClick={() => openTool(t)}
                    className="flex w-[72px] shrink-0 flex-col items-center gap-1.5 rounded-2xl py-1.5 active:bg-black/5"
                  >
                    <span className="flex size-[52px] items-center justify-center rounded-full bg-[#F2F2F7]">
                      <Icon className="size-[22px]" strokeWidth={1.8} aria-hidden />
                    </span>
                    <span className="text-[12px] font-medium">{t.title}</span>
                  </button>
                );
              })}
            </div>
          </>
        ) : tool.id === "adjustments" ? (
          <AdjustPanel
            adjust={adjust}
            setAdjust={setAdjust}
            active={adjustKey}
            setActive={setAdjustKey}
          />
        ) : (
          <>
            {(tool.id === "filters" || tool.id === "glow" || tool.id === "blur") && option && (
              <label className="flex items-center gap-3 px-5 pb-2">
                <span className="w-[64px] text-[13px] font-semibold">Strength</span>
                <input
                  type="range"
                  min={0}
                  max={100}
                  value={Math.round(strength * 100)}
                  onChange={(e) => setStrength(Number(e.target.value) / 100)}
                  className="h-11 flex-1 accent-black"
                />
              </label>
            )}
            {tool.ai && (
              <p className="px-5 pb-2 text-[12px] text-[#6C6C70]">
                Uses AI: your photo is sent to Facecard's server to make this edit.
              </p>
            )}
            <div
              className="no-scrollbar flex gap-2 overflow-x-auto px-3 pb-2"
              role="listbox"
              aria-label={`${tool.title} options`}
            >
              {optionsFor(tool.id).map((o) => {
                const on = option === o;
                const img = tool.ai ? previewURL(tool.id, o) : optionThumbs[o];
                const loading = aiJob?.option === o;
                const ready = tool.ai && !!aiResults[o];
                return (
                  <button
                    key={o}
                    role="option"
                    aria-selected={on}
                    onClick={() =>
                      tool.ai ? pickAI(tool.id, o) : setOption(on && tool.id !== "crop" ? null : o)
                    }
                    className="flex w-[72px] shrink-0 flex-col items-center gap-1"
                  >
                    <span
                      className={`relative flex h-[88px] w-[72px] items-center justify-center overflow-hidden rounded-xl bg-[#F2F2F7] ${
                        on ? "ring-[3px] ring-black" : ""
                      }`}
                    >
                      {img ? (
                        <img src={img} alt="" className="size-full object-cover" />
                      ) : (
                        <span className="px-1 text-center text-[13px] font-semibold">{o}</span>
                      )}
                      {loading && (
                        <span className="absolute inset-0 flex items-center justify-center bg-black/35">
                          <Loader2 className="size-5 animate-spin text-white" aria-hidden />
                        </span>
                      )}
                      {ready && !loading && (
                        <span
                          className="absolute right-1 top-1 size-2.5 rounded-full border-2 border-white bg-[#34C759]"
                          aria-hidden
                        />
                      )}
                    </span>
                    <span className="line-clamp-2 text-center text-[12px] font-medium leading-tight">
                      {o}
                    </span>
                  </button>
                );
              })}
            </div>
          </>
        )}
      </div>

      {busy && (
        <div
          className="fixed inset-0 z-40 flex items-center justify-center bg-black/10"
          role="status"
        >
          <div className="rounded-2xl bg-white/90 px-6 py-5 text-[15px] font-semibold shadow-lg backdrop-blur">
            {busy}
          </div>
        </div>
      )}
      <Toast text={toast.text} />
    </div>
  );
}

function PhotoCanvas({ image }: { image: Canvas }) {
  const ref = useRef<HTMLCanvasElement>(null);
  useEffect(() => {
    const c = ref.current;
    if (!c) return;
    c.width = image.width;
    c.height = image.height;
    c.getContext("2d")?.drawImage(image, 0, 0);
  }, [image]);
  return (
    <canvas
      ref={ref}
      role="img"
      aria-label="Your photo"
      className="max-h-full max-w-full rounded-xl object-contain shadow-[0_2px_12px_rgba(0,0,0,0.08)]"
      style={{ aspectRatio: `${image.width} / ${image.height}` }}
    />
  );
}

function AdjustPanel({
  adjust,
  setAdjust,
  active,
  setActive,
}: {
  adjust: Adjustments;
  setAdjust: (a: Adjustments) => void;
  active: AdjustKey;
  setActive: (k: AdjustKey) => void;
}) {
  const v = Math.round(adjust[active] * 100);
  return (
    <div className="pb-2">
      <label className="flex items-center gap-3 px-5">
        <span className="w-[86px] text-[13px] font-semibold">
          {active} <span className="font-normal text-[#6C6C70]">{v > 0 ? `+${v}` : v}</span>
        </span>
        <input
          type="range"
          min={-100}
          max={100}
          value={v}
          onChange={(e) => setAdjust({ ...adjust, [active]: Number(e.target.value) / 100 })}
          onDoubleClick={() => setAdjust({ ...adjust, [active]: 0 })}
          className="h-11 flex-1 accent-black"
        />
      </label>
      <div
        className="no-scrollbar flex gap-2 overflow-x-auto px-3 pt-1"
        role="group"
        aria-label="Adjustment"
      >
        {ADJUSTMENTS.map((k) => (
          <button
            key={k}
            onClick={() => setActive(k)}
            aria-pressed={active === k}
            className={`min-h-11 shrink-0 rounded-full px-4 text-[14px] ${
              active === k ? "bg-black font-semibold text-white" : "bg-[#F2F2F7] font-medium"
            } ${adjust[k] !== 0 && active !== k ? "ring-2 ring-inset ring-black/40" : ""}`}
          >
            {k}
          </button>
        ))}
      </div>
    </div>
  );
}
