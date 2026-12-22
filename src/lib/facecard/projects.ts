import { useEffect, useState } from "react";
import { files, newProject, recordTool, type EditProject } from "./edits";
import { draw, loadBitmap, toBlob, type Bitmap } from "./imaging";
import { onProjectsChange, store } from "./store";

export const MAX_EDGE = 2048;
const THUMB_EDGE = 480;

function uid() {
  return typeof crypto !== "undefined" && "randomUUID" in crypto
    ? crypto.randomUUID()
    : `${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}`;
}

/** Starts a project from a picked or captured photo. */
export async function createProject(file: Blob): Promise<EditProject> {
  let bmp: ImageBitmap;
  try {
    bmp = await loadBitmap(file);
  } catch {
    throw new Error("Couldn't open that photo. Try a JPEG, PNG or HEIC image.");
  }
  const img = draw(bmp, MAX_EDGE);
  bmp.close();
  const p = newProject(uid(), Date.now(), img.width, img.height);
  const f = files(p);
  const jpeg = await toBlob(img);
  await store.putFile(f.original, jpeg);
  await store.putFile(f.current, jpeg);
  await store.putFile(f.thumb, await toBlob(draw(img, THUMB_EDGE), "image/jpeg", 0.85));
  await store.putProject(p);
  return p;
}

/** Stores a new current image for a project (after Apply, Undo or Redo). */
export async function saveVersion(
  p: EditProject,
  image: Bitmap,
  record?: { tool: string; option: string | null },
): Promise<EditProject> {
  const f = files(p);
  await store.putFile(f.current, await toBlob(draw(image)));
  await store.putFile(f.thumb, await toBlob(draw(image, THUMB_EDGE), "image/jpeg", 0.85));
  const now = Date.now();
  const next = record ? recordTool(p, record.tool, record.option, now) : { ...p, updatedAt: now };
  const sized = { ...next, width: image.width, height: image.height };
  await store.putProject(sized);
  return sized;
}

export async function markSaved(ps: EditProject[]) {
  const now = Date.now();
  for (const p of ps) await store.putProject({ ...p, savedAt: Math.max(now, p.updatedAt) });
}

export function fileName(p: EditProject) {
  const d = new Date(p.updatedAt);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `Facecard ${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}.${pad(d.getMinutes())}.${pad(d.getSeconds())}.jpg`;
}

export async function currentFile(p: EditProject): Promise<File | null> {
  const blob = await store.getFile(files(p).current);
  return blob ? new File([blob], fileName(p), { type: "image/jpeg" }) : null;
}

/** Downloads each photo (the browser's way of saving). */
export async function download(ps: EditProject[]) {
  for (const p of ps) {
    const file = await currentFile(p);
    if (!file) continue;
    const url = URL.createObjectURL(file);
    const a = document.createElement("a");
    a.href = url;
    a.download = file.name;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 4000);
    if (ps.length > 1) await new Promise((r) => setTimeout(r, 350));
  }
  await markSaved(ps);
}

/** True when the browser can share files (most phones). */
export function canShareFiles() {
  if (typeof navigator === "undefined" || !navigator.canShare) return false;
  try {
    return navigator.canShare({ files: [new File([new Blob()], "x.jpg", { type: "image/jpeg" })] });
  } catch {
    return false;
  }
}

/** Opens the system share sheet with the photos; falls back to downloading them. */
export async function share(ps: EditProject[]) {
  const list = (await Promise.all(ps.map(currentFile))).filter((f): f is File => !!f);
  if (list.length && navigator.canShare?.({ files: list })) {
    try {
      await navigator.share({ files: list });
      await markSaved(ps);
    } catch (e) {
      if ((e as Error).name !== "AbortError") throw e;
    }
    return;
  }
  await download(ps);
}

export function useProjects() {
  const [projects, setProjects] = useState<EditProject[] | null>(null);
  useEffect(() => {
    let alive = true;
    const load = () =>
      store
        .allProjects()
        .then((p) => alive && setProjects(p))
        .catch(() => alive && setProjects([]));
    load();
    const off = onProjectsChange(load);
    return () => {
      alive = false;
      off();
    };
  }, []);
  return projects;
}

/** Object URL for a stored image, revoked when it changes or the component goes away. */
export function useFileURL(name: string | null, version?: number) {
  const [url, setUrl] = useState<string | null>(null);
  useEffect(() => {
    if (!name) return;
    let u: string | null = null;
    let alive = true;
    store.getFile(name).then((b) => {
      if (!alive || !b) return;
      u = URL.createObjectURL(b);
      setUrl(u);
    });
    return () => {
      alive = false;
      if (u) URL.revokeObjectURL(u);
    };
  }, [name, version]);
  return url;
}
