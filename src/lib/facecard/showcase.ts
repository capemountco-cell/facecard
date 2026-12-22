import { TOOLS, type ToolId } from "./catalog";

/**
 * A real before/after made with the Facecard AI server, shown on the Photos screen. The
 * "before" portraits are AI-generated, fictional people (no real person's likeness).
 */
export interface ShowcaseSlide {
  tool: ToolId;
  option: string;
  before: string;
  after: string;
}

export const SHOWCASE: ShowcaseSlide[] = [
  { tool: "beards", option: "Short Beard", before: "before-curly", after: "shortbeard" },
  { tool: "hairColors", option: "Lime Green", before: "before-buzz", after: "lime" },
  { tool: "hairColors", option: "Red", before: "before-gown", after: "red" },
  { tool: "hairstyles", option: "Silk Press", before: "before-street", after: "silkpress" },
  { tool: "hairColors", option: "Platinum", before: "before-buzz", after: "platinum" },
  { tool: "smiles", option: "Big Smile", before: "before-street", after: "smile" },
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
