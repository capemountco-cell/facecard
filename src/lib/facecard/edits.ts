/** A photo being edited. Image bytes live in the file store; this holds the metadata. */
export interface EditProject {
  id: string;
  createdAt: number;
  updatedAt: number;
  /** When the latest version was downloaded or shared; null until then. */
  savedAt: number | null;
  /** Tool titles, most recent first, de-duplicated, at most 12. */
  appliedTools: string[];
  /** The option picked in the most recent edit, such as the hair shade; null when that tool has none. */
  lastOption: string | null;
  width: number;
  height: number;
}

export function newProject(id: string, now: number, width: number, height: number): EditProject {
  return {
    id,
    createdAt: now,
    updatedAt: now,
    savedAt: null,
    appliedTools: [],
    lastOption: null,
    width,
    height,
  };
}

export const files = (p: Pick<EditProject, "id">) => ({
  original: `${p.id}-original`,
  current: `${p.id}-current`,
  thumb: `${p.id}-thumb`,
});

/** Records a tool in the applied list, keeping it short and de-duplicated. */
export function recordTool(
  p: EditProject,
  tool: string,
  option: string | null,
  now: number,
): EditProject {
  const tools = [tool, ...p.appliedTools.filter((t) => t !== tool)].slice(0, 12);
  return { ...p, appliedTools: tools, lastOption: option, updatedAt: now };
}

export const isEdited = (p: EditProject) => p.appliedTools.length > 0;

/** True when the latest version of the edit hasn't been saved yet. */
export const needsSave = (p: EditProject) => p.savedAt === null || p.updatedAt > p.savedAt + 1000;

/** Short name for the most recent edit: the exact shade or look, else the tool. */
export const editLabel = (p: EditProject) => p.lastOption ?? p.appliedTools[0] ?? "Edited";

export type EditsFilter = "all" | "unsaved" | "saved";
export const FILTER_TITLES: Record<EditsFilter, string> = {
  all: "All",
  unsaved: "Not saved",
  saved: "Saved",
};

/** What the Edits tab shows for a list of projects. */
export class EditsSummary {
  readonly edits: EditProject[];
  constructor(projects: EditProject[]) {
    this.edits = projects.filter(isEdited).sort((a, b) => b.updatedAt - a.updatedAt);
  }
  get unsaved() {
    return this.edits.filter(needsSave);
  }
  get saved() {
    return this.edits.filter((p) => !needsSave(p));
  }
  /** Filter chips only help once there are enough edits to scroll through. */
  get showsFilters() {
    return this.edits.length >= 4;
  }
  /** With only a few edits there is room, so the tips sit under the grid. */
  get showsTips() {
    return this.edits.length <= 6;
  }
  items(f: EditsFilter) {
    return f === "all" ? this.edits : f === "unsaved" ? this.unsaved : this.saved;
  }
  count(f: EditsFilter) {
    return this.items(f).length;
  }
  static countText(n: number) {
    return `${n} edited photo${n === 1 ? "" : "s"}`;
  }
  static bannerText(n: number) {
    return n === 1 ? "1 edit isn't saved yet" : `${n} edits aren't saved yet`;
  }
}

export interface Tip {
  id: string;
  title: string;
  summary: string;
}

export const TIPS: Tip[] = [
  {
    id: "compare",
    title: "Compare Before & After",
    summary: "Press and hold the photo to see what you started with.",
  },
  {
    id: "hair",
    title: "Try Hair Colors",
    summary: "Each shade is made for your photo. Pick one, then tap Apply to keep it.",
  },
  {
    id: "stack",
    title: "Stack Multiple Edits",
    summary: "Apply one tool, then open another. Undo and redo any step from the top bar.",
  },
  {
    id: "save",
    title: "Save Everything at Once",
    summary: "Use Save all in Edits, or Select to download or share several photos.",
  },
];
