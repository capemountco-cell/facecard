import { Link } from "@tanstack/react-router";
import { ImagePlus } from "lucide-react";
import { useState } from "react";
import { files } from "@/lib/facecard/edits";
import { useFileURL, useProjects } from "@/lib/facecard/projects";
import type { EditProject } from "@/lib/facecard/edits";
import { BottomBar, usePicker } from "./Shell";
import { Showcase } from "./Showcase";

/**
 * Photos tab. A browser can't browse the camera roll, so the screen shows real before/after
 * examples to swipe through and one button to choose a photo. Photos opened before sit in a
 * strip above the button. Everything fits on one screen.
 */
export function PhotosScreen() {
  const picker = usePicker();
  const projects = useProjects();
  const [dragging, setDragging] = useState(false);

  return (
    <div
      className="facecard flex h-dvh flex-col overflow-hidden"
      onDragOver={(e) => {
        e.preventDefault();
        setDragging(true);
      }}
      onDragLeave={(e) => {
        if (e.currentTarget === e.target) setDragging(false);
      }}
      onDrop={(e) => {
        e.preventDefault();
        setDragging(false);
        const f = Array.from(e.dataTransfer.files).find((x) => x.type.startsWith("image/"));
        if (f) picker.openFile(f);
      }}
    >
      <main
        className="mx-auto flex min-h-0 w-full max-w-xl flex-1 flex-col pb-3"
        style={{ paddingTop: "max(16px, env(safe-area-inset-top))" }}
      >
        <header className="flex h-11 shrink-0 items-center px-5">
          <h1 className="text-[30px] font-bold tracking-[-0.5px]">Photos</h1>
        </header>
        <p className="shrink-0 px-5 pb-4 pt-0.5 text-[15px] text-[#6C6C70]">
          Swipe to see what Facecard can do, then try it on your photo.
        </p>

        <Showcase />

        {projects && projects.length > 0 && (
          <section className="shrink-0 pt-3" aria-label="Recently opened">
            <h2 className="px-5 text-[13px] font-semibold uppercase tracking-[0.4px] text-[#6C6C70]">
              Recently opened
            </h2>
            <div className="no-scrollbar mt-2 flex gap-2 overflow-x-auto px-5">
              {projects.map((p) => (
                <RecentCell key={p.id} project={p} />
              ))}
            </div>
          </section>
        )}

        <div className="shrink-0 px-5 pt-4">
          <button
            onClick={picker.choose}
            className={`flex min-h-[54px] w-full items-center justify-center gap-2 rounded-full text-[17px] font-semibold text-white transition active:scale-[0.98] active:opacity-90 ${
              dragging ? "bg-[#3378F5]" : "bg-black"
            }`}
          >
            <ImagePlus className="size-5" aria-hidden />
            {dragging ? "Drop to edit" : "Choose a photo"}
          </button>
        </div>
      </main>
      <BottomBar tab="photos" />
    </div>
  );
}

function RecentCell({ project }: { project: EditProject }) {
  const url = useFileURL(files(project).thumb, project.updatedAt);
  return (
    <Link
      to="/edit/$id"
      params={{ id: project.id }}
      className="relative block size-14 shrink-0 overflow-hidden rounded-xl bg-[#E5E5EA]"
      aria-label={`Open photo from ${new Date(project.createdAt).toLocaleDateString()}`}
    >
      {url && <img src={url} alt="" className="size-full object-cover" />}
    </Link>
  );
}
