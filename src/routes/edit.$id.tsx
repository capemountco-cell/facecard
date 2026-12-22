import { createFileRoute } from "@tanstack/react-router";
import { Editor } from "@/components/facecard/Editor";

export const Route = createFileRoute("/edit/$id")({
  validateSearch: (search: Record<string, unknown>): { next?: string } =>
    typeof search["next"] === "string" && search["next"] ? { next: search["next"] } : {},
  head: () => ({
    meta: [
      { title: "Edit photo — Facecard" },
      { name: "description", content: "Edit your photo with Facecard." },
      { name: "robots", content: "noindex" },
    ],
  }),
  component: EditRoute,
});

function EditRoute() {
  const { id } = Route.useParams();
  const { next } = Route.useSearch();
  const queue = next ? next.split(",").filter(Boolean) : [];
  return <Editor key={id} id={id} next={queue} />;
}
