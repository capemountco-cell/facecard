import { Link, useNavigate } from "@tanstack/react-router";
import { Camera, Images, Loader2 } from "lucide-react";
import { createContext, useCallback, useContext, useRef, useState, type ReactNode } from "react";
import { createProject } from "@/lib/facecard/projects";

interface PickerAPI {
  choose: () => void;
  takePhoto: () => void;
  openFile: (file: File) => void;
  busy: boolean;
  error: string | null;
  clearError: () => void;
}

const PickerContext = createContext<PickerAPI | null>(null);

export function usePicker() {
  const p = useContext(PickerContext);
  if (!p) throw new Error("usePicker outside Shell");
  return p;
}

/** Hidden file inputs for choosing or taking a photo, shared by both tabs. */
export function PickerProvider({ children }: { children: ReactNode }) {
  const navigate = useNavigate();
  const chooseRef = useRef<HTMLInputElement>(null);
  const cameraRef = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const openFile = useCallback(
    async (file: File) => {
      setBusy(true);
      setError(null);
      try {
        const p = await createProject(file);
        await navigate({ to: "/edit/$id", params: { id: p.id } });
      } catch (e) {
        setError((e as Error).message);
      } finally {
        setBusy(false);
      }
    },
    [navigate],
  );

  const onChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const f = e.target.files?.[0];
    e.target.value = "";
    if (f) openFile(f);
  };

  const api: PickerAPI = {
    choose: () => chooseRef.current?.click(),
    takePhoto: () => cameraRef.current?.click(),
    openFile,
    busy,
    error,
    clearError: () => setError(null),
  };

  return (
    <PickerContext.Provider value={api}>
      {children}
      <input
        ref={chooseRef}
        type="file"
        accept="image/*"
        className="hidden"
        onChange={onChange}
        aria-hidden
        tabIndex={-1}
      />
      <input
        ref={cameraRef}
        type="file"
        accept="image/*"
        capture="user"
        className="hidden"
        onChange={onChange}
        aria-hidden
        tabIndex={-1}
      />
      {busy && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/10"
          role="status"
          aria-live="polite"
        >
          <div className="flex items-center gap-3 rounded-2xl bg-white/90 px-6 py-5 shadow-lg backdrop-blur">
            <Loader2 className="size-6 animate-spin" aria-hidden />
            <span className="text-[15px] font-semibold">Opening photo…</span>
          </div>
        </div>
      )}
      {error && (
        <div className="fixed inset-x-0 top-4 z-50 mx-auto w-fit max-w-[90vw]" role="alert">
          <button
            onClick={() => setError(null)}
            className="rounded-full bg-black/85 px-5 py-3 text-[15px] font-semibold text-white"
          >
            {error}
          </button>
        </div>
      )}
    </PickerContext.Provider>
  );
}

export const circleBtn =
  "flex size-[52px] shrink-0 items-center justify-center rounded-full border border-black/[0.08] bg-white shadow-[0_1px_4px_rgba(0,0,0,0.06)] active:scale-95 transition";

/** Camera · Photos | Edits · Gallery, like the iOS app. */
export function BottomBar({ tab }: { tab: "photos" | "edits" }) {
  const picker = usePicker();
  const seg = (active: boolean) =>
    `flex min-h-11 flex-1 items-center justify-center rounded-full text-[16px] font-semibold text-black ${
      active ? "bg-[#F2F2F7]" : ""
    }`;
  return (
    <nav
      className="sticky bottom-0 z-20 mx-auto flex w-full max-w-xl items-center gap-3 bg-[#F2F2F7] px-4 pt-2.5"
      style={{ paddingBottom: "max(8px, env(safe-area-inset-bottom))" }}
      aria-label="Main"
    >
      <button className={circleBtn} onClick={picker.takePhoto} aria-label="Take photo">
        <Camera className="size-[22px]" strokeWidth={1.8} aria-hidden />
      </button>
      <div className="flex flex-1 rounded-full border border-black/[0.08] bg-white p-1 shadow-[0_1px_4px_rgba(0,0,0,0.06)]">
        <Link
          to="/"
          className={seg(tab === "photos")}
          aria-current={tab === "photos" ? "page" : undefined}
        >
          Photos
        </Link>
        <Link
          to="/edits"
          className={seg(tab === "edits")}
          aria-current={tab === "edits" ? "page" : undefined}
        >
          Edits
        </Link>
      </div>
      <button className={circleBtn} onClick={picker.choose} aria-label="Choose a photo">
        <Images className="size-[22px] text-[#3378F5]" strokeWidth={1.8} aria-hidden />
      </button>
    </nav>
  );
}

export function Toast({ text }: { text: string | null }) {
  if (!text) return null;
  return (
    <div
      className="pointer-events-none fixed inset-x-0 top-4 z-50 mx-auto w-fit"
      role="status"
      aria-live="polite"
    >
      <div className="rounded-full bg-black/80 px-[18px] py-3 text-[15px] font-semibold text-white">
        {text}
      </div>
    </div>
  );
}

export function useToast() {
  const [text, setText] = useState<string | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const show = useCallback((t: string) => {
    setText(t);
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setText(null), 2200);
  }, []);
  return { text, show };
}
