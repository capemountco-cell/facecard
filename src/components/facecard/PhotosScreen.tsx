import { Link } from "@tanstack/react-router";
import { Camera, ImagePlus } from "lucide-react";
import { useState } from "react";
import { files } from "@/lib/facecard/edits";
import { useFileURL, useProjects } from "@/lib/facecard/projects";
import type { EditProject } from "@/lib/facecard/edits";
import { BottomBar, usePicker } from "./Shell";

/** Photos tab: pick or take a photo, and reopen photos you've opened before. */
export function PhotosScreen() {
  const picker = usePicker();
  const projects = useProjects();
  const [dragging, setDragging] = useState(false);

  return (
    <div
      className="facecard flex min-h-dvh flex-col"
      onDragOver={(e) => {
        e.preventDefault();
        setDragging(true);
      }}
      onDragLeave={() => setDragging(false)}
      onDrop={(e) => {
        e.preventDefault();
        setDragging(false);
        const f = Array.from(e.dataTransfer.files).find((x) => x.type.startsWith("image/"));
        if (f) picker.openFile(f);
      }}
    >
      <main
        className="mx-auto w-full max-w-xl flex-1 pb-6"
        style={{ paddingTop: "max(16px, env(safe-area-inset-top))" }}
      >
        <header className="flex h-11 items-center px-5">
          <h1 className="text-[30px] font-bold tracking-[-0.5px]">Photos</h1>
        </header>
        <p className="px-5 pt-0.5 text-[15px] text-[#6C6C70]">
          Pick a photo with a face to start editing.
        </p>

        <section
          className={`mx-5 mt-4 rounded-2xl border-2 border-dashed bg-white p-5 transition ${
            dragging ? "border-[#3378F5] bg-[#EEF4FF]" : "border-transparent"
          }`}
          aria-label="Add a photo"
        >
          <div className="flex items-center gap-3">
            <span
              className="flex size-11 items-center justify-center rounded-xl bg-[#EEF0FF]"
              aria-hidden
            >
              <ImagePlus className="size-[22px] text-[#5B4BEB]" strokeWidth={1.8} />
            </span>
            <div>
              <p className="text-[17px] font-semibold">Edit a photo</p>
              <p className="text-[13px] text-[#6C6C70]">
                Choose one, take a selfie, or drop a file here.
              </p>
            </div>
          </div>
          <div className="mt-4 flex gap-2">
            <button
              onClick={picker.choose}
              className="flex min-h-11 flex-1 items-center justify-center gap-2 whitespace-nowrap rounded-full bg-black px-3 text-[15px] font-semibold text-white active:opacity-80"
            >
              <ImagePlus className="size-[18px]" aria-hidden /> Choose photo
            </button>
            <button
              onClick={picker.takePhoto}
              className="flex min-h-11 flex-1 items-center justify-center gap-2 whitespace-nowrap rounded-full border border-black/[0.08] bg-[#F2F2F7] px-3 text-[15px] font-semibold active:opacity-80"
            >
              <Camera className="size-[18px]" aria-hidden /> Take selfie
            </button>
          </div>
        </section>

        <h2 className="px-5 pt-6 text-[20px] font-bold">Recently opened</h2>
        {projects === null ? (
          <div className="mt-3 grid grid-cols-3 gap-0.5 px-0.5 sm:grid-cols-4">
            {Array.from({ length: 6 }, (_, i) => (
              <div key={i} className="fc-skeleton aspect-square" />
            ))}
          </div>
        ) : projects.length === 0 ? (
          <p className="px-5 pt-2 text-[15px] text-[#6C6C70]">
            Photos you open show up here, so you can pick up where you left off. Everything stays in
            this browser.
          </p>
        ) : (
          <div className="mt-3 grid grid-cols-3 gap-0.5 px-0.5 sm:grid-cols-4">
            {projects.map((p) => (
              <RecentCell key={p.id} project={p} />
            ))}
          </div>
        )}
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
      className="relative block aspect-square overflow-hidden bg-[#E5E5EA]"
      aria-label={`Open photo from ${new Date(project.createdAt).toLocaleDateString()}`}
    >
      {url && <img src={url} alt="" className="size-full object-cover" />}
    </Link>
  );
}
