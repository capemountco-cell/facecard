import { TOOLS, type ToolId } from "./catalog";

/** A real before/after made with the Facecard AI server, shown on the Photos screen. */
export interface ShowcaseSlide {
  tool: ToolId;
  option: string;
  before: string;
  after: string;
}

export const SHOWCASE: ShowcaseSlide[] = [
  { tool: "hairColors", option: "Platinum", before: "before-f", after: "platinum" },
  { tool: "hairstyles", option: "Box Braids", before: "before-bf", after: "braids" },
  { tool: "age", option: "Older", before: "before-m", after: "older" },
  { tool: "glasses", option: "Sunglasses", before: "before-bm", after: "sunglasses" },
  { tool: "smiles", option: "Big Smile", before: "before-m", after: "smile" },
  { tool: "headshots", option: "Corporate", before: "before-f", after: "headshot" },
].map((s) => ({
  ...s,
  tool: s.tool as ToolId,
  before: `/showcase/${s.before}.jpg`,
  after: `/showcase/${s.after}.jpg`,
}));

export function showcaseCaption(slide: ShowcaseSlide) {
  const title = TOOLS.find((t) => t.id === slide.tool)?.title ?? slide.tool;
  return { title, option: slide.option };
}

/** The slide index after `i`, wrapping round. */
export function nextSlide(i: number, count = SHOWCASE.length) {
  return count === 0 ? 0 : (i + 1) % count;
}
