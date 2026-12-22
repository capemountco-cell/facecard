import type { AdjustKey, BlurName, CropName, FilterName, GlowName } from "./catalog";

/* ---------- Pure helpers (unit tested) ---------- */

export function fitSize(w: number, h: number, maxEdge: number) {
  const s = Math.min(1, maxEdge / Math.max(w, h));
  return { width: Math.max(1, Math.round(w * s)), height: Math.max(1, Math.round(h * s)) };
}

/** Centre crop of a w×h image to the aspect ratio a = width / height. */
export function centreCrop(w: number, h: number, a: number) {
  if (w / h > a) {
    const sw = Math.round(h * a);
    return { sx: Math.round((w - sw) / 2), sy: 0, sw, sh: h };
  }
  const sh = Math.round(w / a);
  return { sx: 0, sy: Math.round((h - sh) / 2), sw: w, sh };
}

/** Source rectangle for drawing `src` so it covers `dst` (same idea as CSS object-fit: cover). */
export function coverRect(srcW: number, srcH: number, dstW: number, dstH: number) {
  return centreCrop(srcW, srcH, dstW / dstH);
}

export const CROP_ASPECT: Partial<Record<CropName, number>> = {
  Square: 1,
  "4:5": 4 / 5,
  "3:4": 3 / 4,
  "9:16": 9 / 16,
  "16:9": 16 / 9,
};

export interface FilterSpec {
  css: string;
  /** Colour laid over the photo with the given blend mode. */
  tint?: { color: string; mode: GlobalCompositeOperation };
}

export const FILTER_SPECS: Record<FilterName, FilterSpec> = {
  Vivid: { css: "saturate(1.45) contrast(1.08)" },
  Warm: { css: "saturate(1.1)", tint: { color: "rgba(255,150,60,0.16)", mode: "soft-light" } },
  Cool: { css: "saturate(1.05)", tint: { color: "rgba(60,140,255,0.16)", mode: "soft-light" } },
  Chrome: { css: "contrast(1.15) saturate(1.25) brightness(1.03)" },
  Fade: { css: "contrast(0.82) saturate(0.8) brightness(1.08)" },
  Instant: {
    css: "sepia(0.22) contrast(1.05) saturate(1.1)",
    tint: { color: "rgba(255,220,170,0.12)", mode: "soft-light" },
  },
  Process: {
    css: "contrast(1.1) saturate(0.9)",
    tint: { color: "rgba(40,90,160,0.18)", mode: "soft-light" },
  },
  Transfer: { css: "sepia(0.35) contrast(1.08) saturate(1.05)" },
  Mono: { css: "grayscale(1)" },
  Noir: { css: "grayscale(1) contrast(1.4) brightness(0.95)" },
  Tonal: { css: "grayscale(1) contrast(0.9) brightness(1.06)" },
};

export type Adjustments = Record<AdjustKey, number>; // each −1…1, 0 = unchanged

export const ZERO_ADJUST: Adjustments = {
  Brightness: 0,
  Contrast: 0,
  Saturation: 0,
  Warmth: 0,
  Exposure: 0,
  Sharpness: 0,
  Vignette: 0,
};

export const isIdentity = (a: Adjustments) => Object.values(a).every((v) => v === 0);

/** The CSS filter part of the adjustments (warmth, sharpness and vignette are drawn separately). */
export function adjustCSS(a: Adjustments): string {
  const parts: string[] = [];
  const b = 1 + a.Brightness * 0.35;
  const e = Math.pow(2, a.Exposure * 0.8);
  if (b * e !== 1) parts.push(`brightness(${+(b * e).toFixed(3)})`);
  if (a.Contrast) parts.push(`contrast(${+(1 + a.Contrast * 0.5).toFixed(3)})`);
  if (a.Saturation) parts.push(`saturate(${+(1 + a.Saturation).toFixed(3)})`);
  return parts.join(" ") || "none";
}

/* ---------- Canvas work (browser only) ---------- */

export type Bitmap = ImageBitmap | HTMLCanvasElement;

export function canvas(w: number, h: number) {
  const c = document.createElement("canvas");
  c.width = w;
  c.height = h;
  return c;
}

function ctx2d(c: HTMLCanvasElement) {
  const x = c.getContext("2d");
  if (!x) throw new Error("This browser can't edit images.");
  return x;
}

export async function loadBitmap(blob: Blob): Promise<ImageBitmap> {
  return createImageBitmap(blob, { imageOrientation: "from-image" });
}

/** Draws an image scaled to fit maxEdge (or its own size). */
export function draw(src: Bitmap, maxEdge = 4096) {
  const { width, height } = fitSize(src.width, src.height, maxEdge);
  const c = canvas(width, height);
  const x = ctx2d(c);
  x.imageSmoothingQuality = "high";
  x.drawImage(src, 0, 0, width, height);
  return c;
}

export function toBlob(c: HTMLCanvasElement, type = "image/jpeg", quality = 0.92): Promise<Blob> {
  return new Promise((resolve, reject) =>
    c.toBlob(
      (b) => (b ? resolve(b) : reject(new Error("Couldn't encode the image."))),
      type,
      quality,
    ),
  );
}

export async function toBase64JPEG(src: Bitmap, maxEdge: number, quality = 0.88) {
  const blob = await toBlob(draw(src, maxEdge), "image/jpeg", quality);
  const buf = new Uint8Array(await blob.arrayBuffer());
  let s = "";
  for (let i = 0; i < buf.length; i += 0x8000)
    s += String.fromCharCode(...buf.subarray(i, i + 0x8000));
  return btoa(s);
}

export async function fromBase64(b64: string): Promise<ImageBitmap> {
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return loadBitmap(new Blob([bytes], { type: "image/jpeg" }));
}

/** Mixes `edited` over `base` at the given strength (0…1). */
function mix(base: Bitmap, edited: HTMLCanvasElement, strength: number) {
  if (strength >= 1) return edited;
  const c = draw(base);
  const x = ctx2d(c);
  x.globalAlpha = strength;
  x.drawImage(edited, 0, 0, c.width, c.height);
  return c;
}

export function applyFilter(src: Bitmap, name: FilterName, strength = 1) {
  const spec = FILTER_SPECS[name];
  const c = canvas(src.width, src.height);
  const x = ctx2d(c);
  x.filter = spec.css;
  x.drawImage(src, 0, 0);
  x.filter = "none";
  if (spec.tint) {
    x.globalCompositeOperation = spec.tint.mode;
    x.fillStyle = spec.tint.color;
    x.fillRect(0, 0, c.width, c.height);
    x.globalCompositeOperation = "source-over";
  }
  return mix(src, c, strength);
}

function blurred(src: Bitmap, radius: number) {
  const c = canvas(src.width, src.height);
  const x = ctx2d(c);
  // Draw on a padded canvas so edges don't fade to transparent.
  const pad = Math.ceil(radius * 2);
  const big = canvas(src.width + pad * 2, src.height + pad * 2);
  const bx = ctx2d(big);
  bx.drawImage(src, pad, pad);
  bx.drawImage(src, 0, 0, 1, src.height, 0, pad, pad, src.height);
  bx.drawImage(src, src.width - 1, 0, 1, src.height, pad + src.width, pad, pad, src.height);
  bx.drawImage(big, 0, pad, big.width, 1, 0, 0, big.width, pad);
  bx.drawImage(big, 0, pad + src.height - 1, big.width, 1, 0, pad + src.height, big.width, pad);
  x.filter = `blur(${radius}px)`;
  x.drawImage(big, -pad, -pad);
  x.filter = "none";
  return c;
}

export function applyGlow(src: Bitmap, name: GlowName, strength = 1) {
  const side = Math.max(src.width, src.height);
  const c = draw(src);
  const x = ctx2d(c);
  const settings: Record<
    GlowName,
    { r: number; a: number; mode: GlobalCompositeOperation; tint?: string }
  > = {
    Glow: { r: side / 120, a: 0.35, mode: "screen" },
    "Soft Focus": { r: side / 160, a: 0.5, mode: "source-over" },
    Dreamy: { r: side / 60, a: 0.45, mode: "screen" },
    Golden: { r: side / 100, a: 0.3, mode: "screen", tint: "rgba(255,180,90,0.18)" },
  };
  const s = settings[name];
  x.globalAlpha = s.a;
  x.globalCompositeOperation = s.mode;
  x.drawImage(blurred(src, s.r), 0, 0);
  x.globalAlpha = 1;
  if (s.tint) {
    x.globalCompositeOperation = "soft-light";
    x.fillStyle = s.tint;
    x.fillRect(0, 0, c.width, c.height);
  }
  x.globalCompositeOperation = "source-over";
  return mix(src, c, strength);
}

/** Keeps an oval around the centre sharp and blurs the rest, like a portrait lens. */
export function applyBlur(src: Bitmap, name: BlurName, strength = 1) {
  const side = Math.max(src.width, src.height);
  const out = blurred(src, side / (name === "Strong" ? 45 : 90));
  const sharp = canvas(src.width, src.height);
  const sx = ctx2d(sharp);
  sx.drawImage(src, 0, 0);
  sx.globalCompositeOperation = "destination-in";
  const r = Math.min(src.width, src.height) * 0.42;
  const g = sx.createRadialGradient(
    src.width / 2,
    src.height * 0.45,
    r * 0.55,
    src.width / 2,
    src.height * 0.45,
    r * 1.25,
  );
  g.addColorStop(0, "rgba(0,0,0,1)");
  g.addColorStop(1, "rgba(0,0,0,0)");
  sx.fillStyle = g;
  sx.fillRect(0, 0, src.width, src.height);
  const ox = ctx2d(out);
  ox.drawImage(sharp, 0, 0);
  return mix(src, out, strength);
}

export function applyCrop(src: Bitmap, name: CropName) {
  if (name === "Rotate") {
    const c = canvas(src.height, src.width);
    const x = ctx2d(c);
    x.translate(c.width, 0);
    x.rotate(Math.PI / 2);
    x.drawImage(src, 0, 0);
    return c;
  }
  if (name === "Flip") {
    const c = canvas(src.width, src.height);
    const x = ctx2d(c);
    x.translate(c.width, 0);
    x.scale(-1, 1);
    x.drawImage(src, 0, 0);
    return c;
  }
  const a = CROP_ASPECT[name];
  if (!a) return draw(src);
  const r = centreCrop(src.width, src.height, a);
  const c = canvas(r.sw, r.sh);
  ctx2d(c).drawImage(src, r.sx, r.sy, r.sw, r.sh, 0, 0, r.sw, r.sh);
  return c;
}

export function applyAdjustments(src: Bitmap, a: Adjustments) {
  const c = canvas(src.width, src.height);
  const x = ctx2d(c);
  x.filter = adjustCSS(a);
  x.drawImage(src, 0, 0);
  x.filter = "none";
  if (a.Warmth) {
    x.globalCompositeOperation = "soft-light";
    x.fillStyle =
      a.Warmth > 0 ? `rgba(255,150,50,${a.Warmth * 0.3})` : `rgba(60,140,255,${-a.Warmth * 0.3})`;
    x.fillRect(0, 0, c.width, c.height);
    x.globalCompositeOperation = "source-over";
  }
  if (a.Sharpness > 0) {
    // Unsharp mask: add back the difference between the photo and a blurred copy.
    const amount = a.Sharpness * 1.2;
    const soft = blurred(c, Math.max(1, Math.max(c.width, c.height) / 900));
    const px = x.getImageData(0, 0, c.width, c.height);
    const sp = ctx2d(soft).getImageData(0, 0, c.width, c.height).data;
    const d = px.data;
    for (let i = 0; i < d.length; i += 4) {
      for (let k = i; k < i + 3; k++) d[k] = d[k]! + (d[k]! - sp[k]!) * amount;
    }
    x.putImageData(px, 0, 0);
  } else if (a.Sharpness < 0) {
    const soft = blurred(c, (-a.Sharpness * Math.max(c.width, c.height)) / 400);
    x.drawImage(soft, 0, 0);
  }
  if (a.Vignette) {
    const r = Math.hypot(c.width, c.height) / 2;
    const g = x.createRadialGradient(
      c.width / 2,
      c.height / 2,
      r * 0.45,
      c.width / 2,
      c.height / 2,
      r,
    );
    const v = Math.abs(a.Vignette) * 0.65;
    g.addColorStop(0, "rgba(0,0,0,0)");
    g.addColorStop(1, a.Vignette > 0 ? `rgba(0,0,0,${v})` : `rgba(255,255,255,${v})`);
    x.fillStyle = g;
    x.fillRect(0, 0, c.width, c.height);
  }
  return c;
}

/** Fits an AI result back onto the original photo's shape and size. */
export function fitAIResult(result: Bitmap, width: number, height: number) {
  const r = coverRect(result.width, result.height, width, height);
  const c = canvas(width, height);
  const x = ctx2d(c);
  x.imageSmoothingQuality = "high";
  x.drawImage(result, r.sx, r.sy, r.sw, r.sh, 0, 0, width, height);
  return c;
}
