import { createFileRoute } from "@tanstack/react-router";
import { PhotosScreen } from "@/components/facecard/PhotosScreen";
import { PickerProvider } from "@/components/facecard/Shell";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "Facecard — face & photo editor" },
      {
        name: "description",
        content:
          "Try new hair colors, hairstyles, beards and smiles on your photos, then save or share them.",
      },
      { property: "og:title", content: "Facecard — face & photo editor" },
      {
        property: "og:description",
        content:
          "Try new hair colors, hairstyles, beards and smiles on your photos, then save or share them.",
      },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary" },
    ],
  }),
  component: () => (
    <PickerProvider>
      <PhotosScreen />
    </PickerProvider>
  ),
});
