import { describe, expect, it } from "vitest";
import { AI_OPTIONS, TOOLS, aiSize, labelForTile, optionsFor, previewURL, slug } from "../catalog";
import { EditsSummary, editLabel, needsSave, newProject, recordTool } from "../edits";
import { AI_ENDPOINT, makeRequest, parseResponse } from "../ai";
import { CROP_ASPECT, adjustCSS, centreCrop, coverRect, fitSize, ZERO_ADJUST } from "../imaging";

const edited = (id: string, tool: string, option: string | null, t: number) =>
  recordTool(newProject(id, t, 100, 100), tool, option, t);

describe("catalogue", () => {
  it("lists every AI tool with options and a picture for most of them", () => {
    for (const t of TOOLS.filter((x) => x.ai)) {
      expect(AI_OPTIONS[t.id]?.length, t.id).toBeGreaterThan(0);
    }
    expect(previewURL("hairColors", "Lime Green")).toMatch(
      /^\/previews\/ai-hairColors-lime-green-[fm]\.jpg$/,
    );
    expect(previewURL("hairColors", "Nope")).toBeNull();
    expect(slug("Text & Logos")).toBe("text-logos");
  });

  it("matches the iOS rules for AI sizes and tile labels", () => {
    expect(aiSize(600, 900)).toBe("1024x1536");
    expect(aiSize(1600, 900)).toBe("1536x1024");
    expect(aiSize(1000, 1000)).toBe("1024x1024");
    expect(labelForTile("hairColors", "Platinum")).toBe("Platinum");
    expect(labelForTile("crop", "Square")).toBeNull();
    expect(labelForTile("adjustments", null)).toBeNull();
    expect(optionsFor("crop")).toContain("Rotate");
    expect(optionsFor("adjustments")).toEqual([]);
  });
});

describe("edits", () => {
  it("records tools without repeats and shows the exact shade", () => {
    let p = newProject("a", 1, 10, 10);
    p = recordTool(p, "Retouch", null, 2);
    p = recordTool(p, "Filters", "Warm", 3);
    p = recordTool(p, "Retouch", null, 4);
    expect(p.appliedTools).toEqual(["Retouch", "Filters"]);
    expect(editLabel(p)).toBe("Retouch");
    p = recordTool(p, "Hair colors", "Lime Green", 5);
    expect(editLabel(p)).toBe("Lime Green");
    expect(editLabel(newProject("b", 1, 1, 1))).toBe("Edited");
  });

  it("counts, filters and sizes the Edits tab", () => {
    const untouched = newProject("u", 1, 10, 10);
    const fresh = edited("f", "Hair colors", "Blonde", 5000);
    const saved = { ...edited("s", "Smiles", "Grin", 4000), savedAt: 4500 };
    const changed = { ...edited("c", "Age", "Older", 9000), savedAt: 2000 };
    const s = new EditsSummary([untouched, saved, fresh, changed]);
    expect(s.edits.map((p) => p.id)).toEqual(["c", "f", "s"]);
    expect(s.unsaved.map((p) => p.id)).toEqual(["c", "f"]);
    expect(s.count("saved")).toBe(1);
    expect(needsSave(saved)).toBe(false);
    expect(s.showsFilters).toBe(false);
    expect(s.showsTips).toBe(true);
    const many = new EditsSummary(
      Array.from({ length: 8 }, (_, i) => edited(`m${i}`, "Filters", "Vivid", i)),
    );
    expect(many.showsFilters).toBe(true);
    expect(many.showsTips).toBe(false);
    expect(EditsSummary.bannerText(1)).toBe("1 edit isn't saved yet");
    expect(EditsSummary.bannerText(3)).toBe("3 edits aren't saved yet");
    expect(EditsSummary.countText(1)).toBe("1 edited photo");
  });
});

describe("AI client", () => {
  it("sends the same request as the iOS app", () => {
    const { url, init } = makeRequest("AAAA", 600, 900, "beards", "Stubble");
    expect(url).toBe(AI_ENDPOINT);
    expect(init.method).toBe("POST");
    expect(init.headers.Authorization).toMatch(/^Bearer /);
    expect(JSON.parse(init.body)).toEqual({
      image: "AAAA",
      effect: "beards",
      option: "Stubble",
      size: "1024x1536",
    });
  });

  it("returns the image or a readable error", () => {
    expect(parseResponse(200, { image: "abc" })).toBe("abc");
    expect(() => parseResponse(503, { error: "AI server is not configured." })).toThrow(
      "not configured",
    );
    expect(() => parseResponse(200, {})).toThrow("unexpected response");
    expect(() => parseResponse(500, null)).toThrow("unexpected response");
  });
});

describe("image maths", () => {
  it("fits and crops sizes", () => {
    expect(fitSize(4000, 3000, 2048)).toEqual({ width: 2048, height: 1536 });
    expect(fitSize(800, 600, 2048)).toEqual({ width: 800, height: 600 });
    expect(centreCrop(1000, 500, 1)).toEqual({ sx: 250, sy: 0, sw: 500, sh: 500 });
    expect(centreCrop(600, 1200, CROP_ASPECT["4:5"]!)).toEqual({
      sx: 0,
      sy: 225,
      sw: 600,
      sh: 750,
    });
    expect(coverRect(1024, 1536, 1000, 1500)).toEqual({ sx: 0, sy: 0, sw: 1024, sh: 1536 });
  });

  it("turns adjustments into a CSS filter", () => {
    expect(adjustCSS(ZERO_ADJUST)).toBe("none");
    expect(adjustCSS({ ...ZERO_ADJUST, Contrast: 0.5, Saturation: -1 })).toBe(
      "contrast(1.25) saturate(0)",
    );
    expect(adjustCSS({ ...ZERO_ADJUST, Brightness: 1 })).toBe("brightness(1.35)");
  });
});

describe("showcase", async () => {
  const { SHOWCASE, nextSlide, showcaseCaption } = await import("../showcase");
  const fs = await import("node:fs");
  it("has a real before and after image for each slide, each a different look", () => {
    expect(SHOWCASE.length).toBeGreaterThanOrEqual(4);
    expect(new Set(SHOWCASE.map((s) => `${s.tool}/${s.option}`)).size).toBe(SHOWCASE.length);
    for (const s of SHOWCASE) {
      for (const path of [s.before, s.after]) expect(fs.existsSync(`public${path}`)).toBe(true);
      expect(s.before).not.toBe(s.after);
    }
  });
  it("captions use the tool's title and wrap round", () => {
    expect(showcaseCaption(SHOWCASE[0]!)).toEqual({ title: "Beards", option: "Short Beard" });
    expect(nextSlide(SHOWCASE.length - 1)).toBe(0);
    expect(nextSlide(0)).toBe(1);
  });
});

describe("hair colours", async () => {
  const fs = await import("node:fs");
  it("offer store-style shades, each with a preview, all known to the AI server", () => {
    const shades = AI_OPTIONS["hairColors"]!;
    for (const s of [
      "Copper Brown",
      "Caramel",
      "Chestnut",
      "Ash Blonde",
      "Strawberry Blonde",
      "Burgundy",
      "Sun-Kissed Brunette",
      "Sandy Blonde Curls",
    ])
      expect(shades).toContain(s);
    expect(new Set(shades).size).toBe(shades.length);
    const server = fs.readFileSync("server/facecard-ai/index.ts", "utf8");
    const block = server.slice(server.indexOf("hairColors: {"), server.indexOf("hair: {"));
    const onServer = [...block.matchAll(/^ {4}"([^"]+)":/gm)].map((m) => m[1]).sort();
    expect([...shades].sort()).toEqual(onServer);
    for (const s of shades) expect(previewURL("hairColors", s)).not.toBeNull();
  });
});

describe("hairstyles", () => {
  it("include both boho braid looks with previews", () => {
    expect(AI_OPTIONS["hairstyles"]).toContain("Honey Boho Braids");
    expect(previewURL("hairstyles", "Honey Boho Braids")).toBe(
      "/previews/ai-hairstyles-honey-boho-braids-f.jpg",
    );
    expect(AI_OPTIONS["hairstyles"]).toContain("Boho Braids");
    expect(previewURL("hairstyles", "Boho Braids")).toBe(
      "/previews/ai-hairstyles-boho-braids-f.jpg",
    );
  });
});

describe("eye colours", () => {
  it("offer natural and contact-lens shades with previews, matching the AI server", async () => {
    const fs = await import("node:fs");
    const shades = AI_OPTIONS["eyeColors"]!;
    expect(shades[0]).toBe("Hazel Green");
    const server = fs.readFileSync("server/facecard-ai/index.ts", "utf8");
    const block = server.slice(server.indexOf("eyeColors: {"), server.indexOf("hairColors: {"));
    const onServer = [...block.matchAll(/^ {4}"([^"]+)":/gm)].map((m) => m[1]).sort();
    expect([...shades].sort()).toEqual(onServer);
    for (const s of shades) expect(previewURL("eyeColors", s)).not.toBeNull();
  });
});
