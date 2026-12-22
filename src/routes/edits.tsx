import { createFileRoute } from "@tanstack/react-router";
import { EditsScreen } from "@/components/facecard/EditsScreen";
import { PickerProvider } from "@/components/facecard/Shell";

export const Route = createFileRoute("/edits")({
  head: () => ({
    meta: [
      { title: "Edits — Facecard" },
      { name: "description", content: "Your edited photos: save, share or keep editing." },
      { property: "og:title", content: "Edits — Facecard" },
      { property: "og:description", content: "Your edited photos: save, share or keep editing." },
    ],
  }),
  component: () => (
    <PickerProvider>
      <EditsScreen />
    </PickerProvider>
  ),
});
