import { PREVIEW_FILES } from "./previews";

/** Tools of the editor. AI tools run on the Facecard server; the rest run in the browser. */
export type ToolId =
  | "hairColors"
  | "hairstyles"
  | "eyeColors"
  | "beards"
  | "smiles"
  | "emotions"
  | "age"
  | "gender"
  | "glasses"
  | "headshots"
  | "hair"
  | "remover"
  | "filters"
  | "adjustments"
  | "glow"
  | "blur"
  | "crop";

export interface Tool {
  id: ToolId;
  title: string;
  ai: boolean;
}

export const TOOLS: Tool[] = [
  { id: "hairColors", title: "Hair colors", ai: true },
  { id: "hairstyles", title: "Hairstyles", ai: true },
  { id: "eyeColors", title: "Eye colors", ai: true },
  { id: "beards", title: "Beards", ai: true },
  { id: "smiles", title: "Smiles", ai: true },
  { id: "emotions", title: "Emotions", ai: true },
  { id: "age", title: "Age", ai: true },
  { id: "gender", title: "Gender", ai: true },
  { id: "glasses", title: "Glasses", ai: true },
  { id: "headshots", title: "Headshots", ai: true },
  { id: "hair", title: "Hair", ai: true },
  { id: "remover", title: "Remover", ai: true },
  { id: "filters", title: "Filters", ai: false },
  { id: "adjustments", title: "Adjustments", ai: false },
  { id: "glow", title: "Glow", ai: false },
  { id: "blur", title: "Blur", ai: false },
  { id: "crop", title: "Crop", ai: false },
];

export function toolById(id: string): Tool | undefined {
  return TOOLS.find((t) => t.id === id);
}

/** Must match the server catalogue in server/facecard-ai/index.ts (and the iOS ToolCatalog). */
export const AI_OPTIONS: Record<string, string[]> = {
  hairColors: [
    "Lime Green",
    "Copper Brown",
    "Blonde",
    "Platinum",
    "Sandy Blonde Curls",
    "Honey Blonde",
    "Caramel",
    "Golden Brown",
    "Strawberry Blonde",
    "Ash Blonde",
    "Cinnamon",
    "Copper",
    "Auburn",
    "Chestnut",
    "Mahogany",
    "Burgundy",
    "Dark Chocolate",
    "Sun-Kissed Brunette",
    "Brown",
    "Black",
    "Rose Gold",
    "Red",
    "Pink",
    "Purple",
    "Blue",
    "Mint",
    "Silver",
  ],
  hairstyles: [
    "Sleek Bun",
    "Butterfly Cut",
    "Glam Blowout",
    "Big Waves",
    "Box Braids",
    "High Ponytail",
    "French Bob",
    "Pixie Cut",
    "Buzz Cut",
    "Curly Top",
    "Slick Back",
    "Long Hair",
    "Waves",
    "High Top Fade",
    "Burst Fade",
    "Taper Fade",
    "Short Twists",
    "Locs",
    "Cornrows",
    "Afro",
    "Short Afro",
    "Knotless Braids",
    "Boho Braids",
    "Honey Boho Braids",
    "Fulani Braids",
    "Bantu Knots",
    "Passion Twists",
    "Faux Locs",
    "Silk Press",
    "Afro Puff",
    "Twist Out",
  ],
  beards: [
    "Hipster",
    "Shaved",
    "Full Beard",
    "Goatee",
    "Stubble",
    "Classic Beard",
    "Short Beard",
    "Beardstache",
    "Stache",
  ],
  smiles: ["Smile", "Big Smile", "Grin", "Neutral"],
  emotions: ["Happy", "Surprised", "Laughing", "Serious", "Confident"],
  age: ["Younger", "Older", "Senior"],
  gender: ["Swap"],
  eyeColors: [
    "Hazel Green",
    "Green",
    "Emerald",
    "Hazel",
    "Amber",
    "Honey",
    "Light Brown",
    "Dark Brown",
    "Grey",
    "Blue Grey",
    "Blue",
    "Ice Blue",
    "Sapphire",
    "Violet",
  ],
  glasses: ["Classic", "Round", "Aviator", "Sunglasses", "Cat-eye", "None"],
  headshots: ["Studio", "Corporate", "Outdoor", "Creative"],
  hair: ["Volume", "Smooth", "Fuller"],
  remover: ["Photobombers", "Distractions", "Text & Logos"],
};

export const FILTERS = [
  "Vivid",
  "Warm",
  "Cool",
  "Chrome",
  "Fade",
  "Instant",
  "Process",
  "Transfer",
  "Mono",
  "Noir",
  "Tonal",
] as const;
export type FilterName = (typeof FILTERS)[number];

export const GLOWS = ["Glow", "Soft Focus", "Dreamy", "Golden"] as const;
export type GlowName = (typeof GLOWS)[number];

export const BLURS = ["Lens", "Strong"] as const;
export type BlurName = (typeof BLURS)[number];

export const CROPS = [
  "Original",
  "Square",
  "4:5",
  "3:4",
  "9:16",
  "16:9",
  "Rotate",
  "Flip",
] as const;
export type CropName = (typeof CROPS)[number];

export const ADJUSTMENTS = [
  "Brightness",
  "Contrast",
  "Saturation",
  "Warmth",
  "Exposure",
  "Sharpness",
  "Vignette",
] as const;
export type AdjustKey = (typeof ADJUSTMENTS)[number];

/** Options listed for a tool (adjustments use sliders instead). */
export function optionsFor(tool: ToolId): string[] {
  switch (tool) {
    case "filters":
      return [...FILTERS];
    case "glow":
      return [...GLOWS];
    case "blur":
      return [...BLURS];
    case "crop":
      return [...CROPS];
    case "adjustments":
      return [];
    default:
      return AI_OPTIONS[tool] ?? [];
  }
}

export function slug(s: string): string {
  return s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

/** URL of the example picture for an AI option, or null when there is none. */
export function previewURL(effect: string, option: string): string | null {
  const base = `ai-${effect}-${slug(option)}`;
  for (const g of ["f", "m"]) {
    if (PREVIEW_FILES.has(`${base}-${g}`)) return `/previews/${base}-${g}.jpg`;
  }
  return null;
}

/** Name shown on an edit's tile: the exact look or shade, or nil for crop/adjust actions. */
export function labelForTile(tool: ToolId, option: string | null): string | null {
  if (!option) return null;
  if (tool === "crop" || tool === "adjustments" || option === "Original") return null;
  return option;
}

/** Size the AI server should return for an image of this shape (same rule as the iOS app). */
export function aiSize(width: number, height: number): string {
  if (height <= 0) return "1024x1024";
  const a = width / height;
  if (a < 0.83) return "1024x1536";
  if (a > 1.2) return "1536x1024";
  return "1024x1024";
}
