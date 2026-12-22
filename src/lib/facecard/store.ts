import type { EditProject } from "./edits";
import { files } from "./edits";

/**
 * Keeps projects and their images in the browser (IndexedDB), so edits survive reloads
 * and never leave the device unless an AI tool is used.
 */
const DB_NAME = "facecard";
const DB_VERSION = 1;

let dbPromise: Promise<IDBDatabase> | null = null;

function db(): Promise<IDBDatabase> {
  if (!dbPromise) {
    dbPromise = new Promise((resolve, reject) => {
      const req = indexedDB.open(DB_NAME, DB_VERSION);
      req.onupgradeneeded = () => {
        const d = req.result;
        if (!d.objectStoreNames.contains("projects"))
          d.createObjectStore("projects", { keyPath: "id" });
        if (!d.objectStoreNames.contains("files")) d.createObjectStore("files");
      };
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error);
    });
  }
  return dbPromise;
}

function run<T>(
  store: string,
  mode: IDBTransactionMode,
  fn: (s: IDBObjectStore) => IDBRequest<T> | void,
) {
  return db().then(
    (d) =>
      new Promise<T>((resolve, reject) => {
        const tx = d.transaction(store, mode);
        const req = fn(tx.objectStore(store));
        tx.oncomplete = () => resolve(req ? req.result : (undefined as T));
        tx.onerror = () => reject(tx.error);
        tx.onabort = () => reject(tx.error ?? new Error("Storage is full or unavailable."));
      }),
  );
}

const listeners = new Set<() => void>();
export function onProjectsChange(fn: () => void) {
  listeners.add(fn);
  return () => listeners.delete(fn);
}
const changed = () => listeners.forEach((l) => l());

export const store = {
  async allProjects(): Promise<EditProject[]> {
    const list = await run<EditProject[]>("projects", "readonly", (s) => s.getAll());
    return list.sort((a, b) => b.updatedAt - a.updatedAt);
  },
  getProject(id: string) {
    return run<EditProject | undefined>("projects", "readonly", (s) => s.get(id));
  },
  async putProject(p: EditProject) {
    await run("projects", "readwrite", (s) => s.put(p));
    changed();
  },
  async deleteProject(p: EditProject) {
    const f = files(p);
    await run("files", "readwrite", (s) => {
      s.delete(f.original);
      s.delete(f.current);
      s.delete(f.thumb);
    });
    await run("projects", "readwrite", (s) => s.delete(p.id));
    changed();
  },
  putFile(name: string, blob: Blob) {
    return run("files", "readwrite", (s) => s.put(blob, name));
  },
  getFile(name: string) {
    return run<Blob | undefined>("files", "readonly", (s) => s.get(name));
  },
};
