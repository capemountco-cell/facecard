import { Link, useNavigate } from "@tanstack/react-router";
import {
  ArrowDownToLine,
  Check,
  ChevronDown,
  Lightbulb,
  Pencil,
  Share,
  Trash2,
} from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import {
  EditsSummary,
  FILTER_TITLES,
  TIPS,
  editLabel,
  files,
  needsSave,
  type EditProject,
  type EditsFilter,
} from "@/lib/facecard/edits";
import { canShareFiles, download, share, useFileURL, useProjects } from "@/lib/facecard/projects";
import { store } from "@/lib/facecard/store";
import { BottomBar, Toast, useToast } from "./Shell";
import { StackTipCard, StackTipSheet } from "./StackTip";

const pill =
  "flex min-h-11 items-center rounded-full border border-black/[0.08] bg-white px-4 text-[15px] font-semibold active:opacity-70";

/** Edits tab: every edited photo, what still needs saving, and batch actions. */
export function EditsScreen() {
  const projects = useProjects();
  const navigate = useNavigate();
  const toast = useToast();
  const [filter, setFilter] = useState<EditsFilter>("all");
  const [selecting, setSelecting] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [busy, setBusy] = useState<string | null>(null);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [tipsOpen, setTipsOpen] = useState(false);
  const [stackTip, setStackTip] = useState(false);

  const s = useMemo(() => new EditsSummary(projects ?? []), [projects]);
  const visible = s.showsFilters ? s.items(filter) : s.edits;
  const selection = visible.filter((p) => selected.has(p.id));
  const shareable = canShareFiles();

  useEffect(() => {
    if (s.edits.length === 0) setSelecting(false);
  }, [s.edits.length]);

  const stopSelecting = () => {
    setSelecting(false);
    setSelected(new Set());
  };

  async function save(items: EditProject[]) {
    if (!items.length) return;
    setBusy(items.length === 1 ? "Saving…" : `Saving ${items.length} photos…`);
    try {
      if (shareable) await share(items);
      else await download(items);
      stopSelecting();
      toast.show(items.length === 1 ? "Saved" : `Saved ${items.length} photos`);
    } catch (e) {
      toast.show((e as Error).message);
    } finally {
      setBusy(null);
    }
  }

  async function shareSelected() {
    try {
      await share(selection);
    } catch (e) {
      toast.show((e as Error).message);
    }
  }

  async function deleteSelected() {
    const n = selection.length;
    for (const p of selection) await store.deleteProject(p);
    setConfirmDelete(false);
    stopSelecting();
    toast.show(n === 1 ? "Edit deleted" : `${n} edits deleted`);
  }

  function editAgain() {
    const ids = selection.map((p) => p.id);
    stopSelecting();
    const [first, ...rest] = ids;
    if (first)
      navigate({ to: "/edit/$id", params: { id: first }, search: { next: rest.join(",") } });
  }

  const unsavedPicked = selection.filter(needsSave).length;

  return (
    <div className="facecard flex min-h-dvh flex-col">
      <main
        className="mx-auto w-full max-w-xl flex-1"
        style={{
          paddingTop: "max(16px, env(safe-area-inset-top))",
          paddingBottom: selecting ? 120 : 20,
        }}
      >
        {selecting ? (
          <>
            <header className="flex h-11 items-center justify-between px-5">
              <button className={pill} onClick={stopSelecting}>
                Cancel
              </button>
              <h1 className="text-[17px] font-semibold" aria-live="polite">
                {selected.size ? `${selection.length} selected` : "Select photos"}
              </h1>
              <button
                className={`${pill} text-[#3378F5]`}
                onClick={() =>
                  setSelected(
                    selection.length === visible.length
                      ? new Set()
                      : new Set(visible.map((p) => p.id)),
                  )
                }
              >
                {selection.length === visible.length ? "Deselect" : "Select all"}
              </button>
            </header>
            <p className="px-5 pt-2.5 text-[15px] text-[#6C6C70]">
              {unsavedPicked > 0
                ? `Tap photos to pick them. ${unsavedPicked} of these ${unsavedPicked === 1 ? "isn't" : "aren't"} saved yet.`
                : "Tap photos to pick them."}
            </p>
          </>
        ) : (
          <>
            <header className="flex h-11 items-center gap-2 px-5">
              <h1 className="flex-1 text-[30px] font-bold tracking-[-0.5px]">Edits</h1>
              {s.edits.length > 0 && (
                <button className={pill} onClick={() => setSelecting(true)}>
                  Select
                </button>
              )}
            </header>
            <p className="px-5 pt-0.5 text-[15px] text-[#6C6C70]">
              {EditsSummary.countText(s.edits.length)}
            </p>
          </>
        )}

        {!selecting && s.unsaved.length > 0 && (
          <div className="mx-5 mt-3.5 flex items-center gap-3 rounded-2xl bg-white py-2 pl-3.5 pr-2">
            <span
              className="flex size-8 shrink-0 items-center justify-center rounded-full bg-[#FFF1E0]"
              aria-hidden
            >
              <ArrowDownToLine className="size-4 text-[#C25E00]" strokeWidth={2.4} />
            </span>
            <p className="flex-1 text-[15px]">{EditsSummary.bannerText(s.unsaved.length)}</p>
            <button
              className="min-h-11 rounded-full bg-black px-4 text-[15px] font-semibold text-white active:opacity-80"
              onClick={() => save(s.unsaved)}
            >
              {s.unsaved.length === 1 ? "Save" : "Save all"}
            </button>
          </div>
        )}

        {!selecting && s.showsFilters && (
          <div className="mt-3.5 flex gap-2 px-5" role="group" aria-label="Filter edits">
            {(Object.keys(FILTER_TITLES) as EditsFilter[]).map((f) => (
              <button
                key={f}
                onClick={() => setFilter(f)}
                aria-pressed={filter === f}
                className={`min-h-9 rounded-full px-3.5 text-[14px] ${
                  filter === f ? "bg-black font-semibold text-white" : "bg-white font-medium"
                }`}
              >
                {FILTER_TITLES[f]} {s.count(f)}
              </button>
            ))}
          </div>
        )}

        {projects === null ? (
          <div className="mt-3 grid grid-cols-3 gap-1 px-1 sm:grid-cols-4">
            {Array.from({ length: 6 }, (_, i) => (
              <div key={i} className="fc-skeleton aspect-[3/4] rounded-[10px]" />
            ))}
          </div>
        ) : (
          <div className="mt-3 grid grid-cols-3 gap-1 px-1 sm:grid-cols-4">
            {visible.map((p) => {
              const on = selected.has(p.id);
              return selecting ? (
                <button
                  key={p.id}
                  onClick={() => {
                    const next = new Set(selected);
                    if (on) next.delete(p.id);
                    else next.add(p.id);
                    setSelected(next);
                  }}
                  aria-pressed={on}
                  aria-label={`${editLabel(p)}, ${needsSave(p) ? "not saved" : "saved"}`}
                  className="text-left"
                >
                  <EditTile project={p} selecting selected={on} />
                </button>
              ) : (
                <Link
                  key={p.id}
                  to="/edit/$id"
                  params={{ id: p.id }}
                  aria-label={`${editLabel(p)}, ${needsSave(p) ? "not saved" : "saved"}`}
                >
                  <EditTile project={p} />
                </Link>
              );
            })}
          </div>
        )}

        {projects !== null && s.edits.length === 0 && (
          <div className="px-5 pt-2">
            <p className="text-[17px] font-semibold">No edits yet</p>
            <p className="pt-1.5 text-[15px] text-[#6C6C70]">
              Pick a photo from the Photos tab. Everything you edit shows up here, ready to save or
              share.
            </p>
          </div>
        )}

        {!selecting && s.showsTips && (
          <div className="mx-5 mt-5 rounded-2xl bg-white">
            <button
              onClick={() => setTipsOpen(!tipsOpen)}
              aria-expanded={tipsOpen}
              className="flex min-h-[60px] w-full items-center gap-3 px-3.5 text-left"
            >
              <span
                className="flex size-8 shrink-0 items-center justify-center rounded-full bg-[#EEF0FF]"
                aria-hidden
              >
                <Lightbulb className="size-4 text-[#5B4BEB]" strokeWidth={2.2} />
              </span>
              <span className="flex-1">
                <span className="block text-[15px] font-semibold">{TIPS.length} quick tips</span>
                <span className="block text-[13px] text-[#6C6C70]">
                  Compare, hair colors, stacking, saving
                </span>
              </span>
              <ChevronDown
                className={`size-4 text-[#8E8E93] transition ${tipsOpen ? "rotate-180" : ""}`}
                aria-hidden
              />
            </button>
            {tipsOpen && (
              <ul className="space-y-2 pb-3.5 pl-[58px] pr-4">
                {TIPS.map((t) =>
                  t.id === "stack" ? (
                    <li key={t.id} className="-ml-12 -mr-1.5 py-1">
                      <StackTipCard onOpen={() => setStackTip(true)} />
                    </li>
                  ) : (
                    <li key={t.id}>
                      <p className="text-[15px] font-semibold">{t.title}</p>
                      <p className="text-[14px] text-[#6C6C70]">{t.summary}</p>
                    </li>
                  ),
                )}
              </ul>
            )}
          </div>
        )}
        {!selecting && s.showsTips && s.edits.length > 0 && (
          <p className="px-6 pt-3 text-[13px] text-[#6C6C70]">
            The grid grows as you edit more photos.
          </p>
        )}
      </main>

      {selecting ? (
        <div
          className="fixed inset-x-3 bottom-0 z-30 mx-auto max-w-[560px]"
          style={{ paddingBottom: "max(8px, env(safe-area-inset-bottom))" }}
        >
          <div
            className={`flex gap-1 rounded-3xl bg-white p-1.5 shadow-[0_4px_16px_rgba(0,0,0,0.12)] ${
              selection.length ? "" : "pointer-events-none opacity-50"
            }`}
            aria-disabled={!selection.length}
          >
            <Action
              label={selection.length ? `Save ${selection.length}` : "Save"}
              onClick={() => save(selection)}
            >
              <ArrowDownToLine className="size-5" aria-hidden />
            </Action>
            <Action label="Share" onClick={shareSelected}>
              <Share className="size-5" aria-hidden />
            </Action>
            <Action label="Edit again" onClick={editAgain}>
              <Pencil className="size-5" aria-hidden />
            </Action>
            <Action label="Delete" danger onClick={() => setConfirmDelete(true)}>
              <Trash2 className="size-5" aria-hidden />
            </Action>
          </div>
        </div>
      ) : (
        <BottomBar tab="edits" />
      )}

      <StackTipSheet open={stackTip} onClose={() => setStackTip(false)} />

      {confirmDelete && (
        <div
          className="fixed inset-0 z-40 flex items-end justify-center bg-black/30 p-3 sm:items-center"
          role="dialog"
          aria-modal
          aria-labelledby="del-title"
        >
          <div className="w-full max-w-sm rounded-2xl bg-white p-5 text-center">
            <h2 id="del-title" className="text-[17px] font-semibold">
              {selection.length === 1 ? "Delete this edit?" : `Delete ${selection.length} edits?`}
            </h2>
            <p className="pt-1.5 text-[14px] text-[#6C6C70]">
              Photos you've already saved or downloaded are kept.
            </p>
            <div className="mt-4 flex gap-2">
              <button
                className="min-h-11 flex-1 rounded-full bg-[#F2F2F7] font-semibold"
                onClick={() => setConfirmDelete(false)}
              >
                Cancel
              </button>
              <button
                className="min-h-11 flex-1 rounded-full bg-[#C4221A] font-semibold text-white"
                onClick={deleteSelected}
              >
                Delete
              </button>
            </div>
          </div>
        </div>
      )}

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

function Action({
  label,
  danger,
  onClick,
  children,
}: {
  label: string;
  danger?: boolean;
  onClick: () => void;
  children: React.ReactNode;
}) {
  return (
    <button
      onClick={onClick}
      className={`flex min-h-16 flex-1 flex-col items-center justify-center gap-1 rounded-2xl text-[12px] font-semibold active:bg-black/5 ${
        danger ? "text-[#C4221A]" : "text-black"
      }`}
    >
      {children}
      {label}
    </button>
  );
}

export function EditTile({
  project,
  selecting = false,
  selected = false,
}: {
  project: EditProject;
  selecting?: boolean;
  selected?: boolean;
}) {
  const url = useFileURL(files(project).thumb, project.updatedAt);
  return (
    <div className="relative aspect-[3/4] overflow-hidden rounded-[10px] bg-white">
      {url && <img src={url} alt="" className="size-full object-cover" />}
      <span className="absolute bottom-1.5 left-1.5 max-w-[calc(100%-12px)] truncate rounded-lg bg-black/60 px-[7px] py-[3px] text-[11px] font-semibold text-white">
        {editLabel(project)}
      </span>
      {selecting ? (
        <span
          className={`absolute right-1.5 top-1.5 flex size-6 items-center justify-center rounded-full border-2 border-white ${
            selected ? "bg-[#3378F5]" : "bg-black/25"
          }`}
          aria-hidden
        >
          {selected && <Check className="size-3 text-white" strokeWidth={3.5} />}
        </span>
      ) : (
        needsSave(project) && (
          <span className="absolute right-1.5 top-1.5 rounded-lg bg-white px-[7px] py-[3px] text-[11px] font-bold text-[#A84F00]">
            Not saved
          </span>
        )
      )}
      {selected && (
        <span
          className="absolute inset-0 rounded-[10px] ring-[3px] ring-inset ring-[#3378F5]"
          aria-hidden
        />
      )}
    </div>
  );
}
