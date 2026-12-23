// Facecard AI endpoint (Supabase Edge Function "facecard-ai").
// The iOS app sends a downscaled JPEG plus an effect id; the prompt is chosen
// here from a fixed catalogue so the API key and prompts never live on device.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const IDENTITY =
  "Edit this photograph of a real person. Keep the exact same person: identity, facial structure, skin tone, eye colour, " +
  "expression (unless asked), pose, camera angle, framing, clothing, lighting and background must stay the same. " +
  "Result must be a natural, photorealistic photo with no added text, borders or watermarks. Only change the following: ";

const HAIR_KEEP = "This is a colour change only: the haircut, hair length, hair outline, hairline, sideburns and curl or coil pattern must stay exactly as they are, pixel for pixel in shape; every strand and coil keeps its own shape and is visibly coloured, with natural light and shadow between coils, slightly deeper colour at the roots and where the hair fades at the sides, and scalp showing through faded areas as it does now. Do not change the eyebrows, beard, moustache, skin, face, clothes or background.";
/** A bright or pale shade, which needs the hair lifted first. */
const lifted = (shade: string) => `recolour only the existing hair ${shade} as a real, freshly done salon bleach-and-dye job. ${HAIR_KEEP}`;
/** A natural shade sold as a box colour: copper browns, caramels, chestnuts, ash blondes and so on. */
const dye = (shade: string) => `recolour only the existing hair ${shade} as a real, freshly done salon colour job with a quality permanent dye, like a popular store-bought box colour applied well (lighten first only if the hair is darker than the shade). ${HAIR_KEEP}`;

/** Iris recolour: only the coloured part of the eye changes, with real iris texture kept. */
const iris = (colour: string) => `change only the colour of the irises of both eyes to ${colour}. Keep the exact same eyes: same pupils and pupil size, same iris size and position, same eye whites, eyelids, eyelashes, eye shape, gaze direction and catchlights; keep a real iris texture (fine radial fibres, a slightly darker ring at the outer edge, subtle variation around the pupil) so it looks like a natural eye, not a flat coloured contact lens. Do not change anything else.`;

/** Options whose detail needs the image model's high quality (slower, costs more). */
const HIGH_QUALITY = new Set(["Sandy Blonde Curls"]);

const CATALOGUE: Record<string, Record<string, string>> = {
  beards: {
    "Hipster": "give him a well-groomed full hipster beard with a styled moustache.",
    "Shaved": "make him completely clean shaven with smooth skin where facial hair was.",
    "Full Beard": "give him a thick, dense full beard about 3 cm long.",
    "Goatee": "give him a neat goatee (chin beard and moustache only, shaved cheeks).",
    "Stubble": "give him light, even three-day stubble.",
    "Classic Beard": "give him a classic medium-length trimmed beard.",
    "Short Beard": "give him a short, neatly trimmed boxed beard.",
    "Beardstache": "give him a short beard with a prominent thicker moustache.",
    "Stache": "give him only a thick moustache, rest of the face clean shaven.",
  },
  hairstyles: {
    "Sleek Bun": "restyle the hair into a sleek, tight bun.",
    "Butterfly Cut": "restyle the hair into a voluminous layered butterfly cut.",
    "Glam Blowout": "restyle the hair into a glossy voluminous glam blowout.",
    "Big Waves": "restyle the hair into long, big loose waves.",
    "Box Braids": "restyle the hair into long box braids.",
    "High Ponytail": "restyle the hair into a sleek high ponytail.",
    "French Bob": "restyle the hair into a chin-length French bob with bangs.",
    "Pixie Cut": "restyle the hair into a short pixie cut.",
    "Buzz Cut": "restyle the hair into a short even buzz cut.",
    "Curly Top": "restyle the hair into a short cut with defined curls on top and faded sides.",
    "Slick Back": "restyle the hair slicked back neatly.",
    "Long Hair": "make the hair long, reaching past the shoulders, same colour.",
    // Styles for Afro-textured hair.
    "Waves": "restyle the hair into a short 360 waves haircut (brushed wave pattern, very short) with a crisp lineup, same colour.",
    "High Top Fade": "restyle the hair into a high-top fade: a tall, flat-topped afro on top with skin-faded sides, same colour.",
    "Burst Fade": "restyle the hair into a burst fade around the ears with short textured coils on top and a crisp lineup, same colour.",
    "Taper Fade": "restyle the hair into short natural coils on top with a clean low taper fade and sharp lineup, same colour.",
    "Short Twists": "restyle the hair into short two-strand sponge twists on top with a taper fade, same colour.",
    "Locs": "restyle the hair into neat shoulder-length locs (dreadlocks), same colour.",
    "Cornrows": "restyle the hair into neat straight-back cornrows, same colour.",
    "Afro": "restyle the hair into a full, rounded natural afro, same colour.",
    "Short Afro": "restyle the hair into a short, shaped natural afro (teeny-weeny afro) with tapered sides, same colour.",
    "Knotless Braids": "restyle the hair into long, medium-size knotless box braids, same colour.",
    "Boho Braids": "restyle the hair into long, waist-length boho knotless braids: medium knotless box braids with loose, curly strands left out all along each braid and loose curly ends, the braiding hair a natural blend of dark brown and warm honey-blonde (a 1B/27/30 mix) with the darker colour at the roots, neat parts and a soft, voluminous bohemian look.",
    "Honey Boho Braids": "restyle the hair into long, waist-length honey boho braids: small, thin knotless braids in M27/30 braiding hair (a blend of honey blonde and light golden brown) with a little dark brown (colour 4) mixed in and darker at the roots, and lots of loose, soft, beachy water-wave curls (loose S-shaped waves, not tight spirals) in colour 30, a soft, muted light honey-brown (not orange), left out all along the braids and at the ends so the waves cover much of the braids; neat parts and a soft, airy, sunlit bohemian look.",
    "Fulani Braids": "restyle the hair into Fulani braids: cornrows along the scalp with long braids, a centre braid and a few beads, same colour.",
    "Bantu Knots": "restyle the hair into neat Bantu knots in sections across the head, same colour.",
    "Passion Twists": "restyle the hair into long, bohemian passion twists, same colour.",
    "Faux Locs": "restyle the hair into long faux locs, same colour.",
    "Silk Press": "restyle natural hair into a sleek, glossy, bouncy silk press past the shoulders, same colour.",
    "Afro Puff": "restyle the hair into a high afro puff on top of the head with smooth edges, same colour.",
    "Twist Out": "restyle the hair into a defined, voluminous twist-out, same colour.",
  },
  smiles: {
    "Smile": "make the person smile naturally with closed lips.",
    "Big Smile": "make the person give a big, natural toothy smile.",
    "Grin": "make the person grin warmly showing teeth.",
    "Neutral": "give the person a relaxed neutral expression.",
  },
  emotions: {
    "Happy": "make the person look genuinely happy and joyful.",
    "Surprised": "make the person look pleasantly surprised.",
    "Laughing": "make the person laugh naturally.",
    "Serious": "make the person look calm and serious.",
    "Confident": "give the person a confident, slight smirk.",
  },
  age: {
    "Younger": "make the person look about 10 years younger, natural skin.",
    "Older": "make the person look about 20 years older, with natural ageing.",
    "Senior": "make the person look like they are in their late seventies, with grey hair and natural wrinkles.",
  },
  gender: {
    "Swap": "render the person as the opposite gender while keeping them recognisably the same individual.",
  },
  glasses: {
    "Classic": "add classic thin black rectangular prescription glasses.",
    "Round": "add round gold wire-frame glasses.",
    "Aviator": "add aviator sunglasses with gold frames.",
    "Sunglasses": "add stylish black sunglasses.",
    "Cat-eye": "add elegant cat-eye glasses.",
    "None": "remove any glasses from the face, showing the natural eyes.",
  },
  headshots: {
    "Studio": "turn this into a professional studio headshot with a soft neutral grey backdrop and flattering studio lighting; dress in a dark blazer.",
    "Corporate": "turn this into a corporate LinkedIn headshot, blurred modern office background, business attire, soft light.",
    "Outdoor": "turn this into a professional outdoor portrait headshot with soft golden-hour light and creamy bokeh background.",
    "Creative": "turn this into a creative editorial headshot with a warm-toned solid colour backdrop and soft directional light.",
  },
  remover: {
    "Photobombers": "remove any other people in the background, filling the area naturally.",
    "Distractions": "remove small distracting objects, litter and clutter from the background.",
    "Text & Logos": "remove visible text, logos and signs from the background and clothing.",
  },
  // Natural eye colours and popular contact-lens shades.
  eyeColors: {
    "Hazel Green": iris("a soft hazel green: a muted sage-to-olive green with a grey-green outer iris, a darker grey-green outer ring and a faint warm golden ring around the pupil"),
    "Green": iris("a clear, natural green"),
    "Emerald": iris("a rich, deep emerald green"),
    "Hazel": iris("hazel: golden light brown around the pupil fading to green towards the edge"),
    "Amber": iris("amber: an even, warm golden-amber like honey-gold"),
    "Honey": iris("honey brown: a light, warm golden brown"),
    "Light Brown": iris("a light, warm medium brown"),
    "Dark Brown": iris("a deep dark brown, almost black-brown"),
    "Grey": iris("a soft, cool grey with silvery flecks"),
    "Blue Grey": iris("blue-grey: a steel blue mixed with grey"),
    "Blue": iris("a natural medium blue"),
    "Ice Blue": iris("a very pale, icy light blue"),
    "Sapphire": iris("a deep, rich sapphire blue"),
    "Violet": iris("a soft violet-blue, like rare violet eyes"),
  },
  // Shades: bright and pale ones as a bleach-and-dye job, natural ones as a store-style box colour.
  hairColors: {
    "Black": lifted("jet black"),
    "Brown": lifted("rich medium brown"),
    "Auburn": lifted("auburn (copper-red brown)"),
    "Honey Blonde": lifted("warm honey blonde"),
    "Blonde": lifted("a warm, buttery light golden blonde from a full bleach"),
    "Platinum": lifted("a creamy platinum blonde (very pale, slightly warm ivory)"),
    "Red": lifted("vivid red"),
    "Pink": lifted("pastel-to-bright pink"),
    "Purple": lifted("vivid purple"),
    "Blue": lifted("vivid blue"),
    "Lime Green": lifted("a soft, matte lime green (a yellow-green like a Granny Smith apple or fresh moss, not neon)"),
    "Mint": lifted("mint green"),
    "Copper Brown": dye("a warm copper brown: a rich cinnamon-copper light brown, deeper brown in the shadows and glowing copper-auburn where light catches the strands"),
    "Cinnamon": dye("cinnamon, a warm medium reddish-brown with soft spice-red tones"),
    "Copper": dye("bright natural copper, a vivid orange-copper like a natural redhead"),
    "Golden Brown": dye("golden brown, a warm light brown with golden reflects"),
    "Caramel": dye("caramel, a warm light golden brown between brown and dark blonde"),
    "Chestnut": dye("chestnut brown, a rich medium brown with a subtle warm red undertone"),
    "Mahogany": dye("mahogany, a deep red-violet brown"),
    "Burgundy": dye("burgundy, a deep wine red with a violet undertone"),
    "Dark Chocolate": dye("dark chocolate brown, a deep neutral dark brown, almost black in the shadows"),
    "Sun-Kissed Brunette": dye("a sun-kissed dark brunette: a deep, cool dark-brown base that is almost black in the shadows and at the roots, with soft caramel and light golden-brown highlights woven through the hair, brightest on the mid-lengths and ends where the sun would lighten them, like a dark brown colour with a highlighting kit"),
    "Strawberry Blonde": dye("strawberry blonde, a light golden blonde with a soft peachy-copper tint"),
    "Ash Blonde": dye("ash blonde, a cool, smoky medium blonde with no yellow or orange"),
    "Rose Gold": dye("rose gold, a soft pinkish-peach blonde"),
    // Short afro-textured hair bleached and curl-sponged: colour and a defined curl texture
    // together, because recolouring a short cut alone reads as a flat, fuzzy cap.
    "Sandy Blonde Curls": "give the existing very short hair a fresh light sandy-blonde bleach and a short, defined curl texture, like short hair that has been bleached and then twisted with a curl sponge: hundreds of small, distinct, springy curls, each about one to two centimetres long, covering the whole head evenly; each curl a light ash-beige blonde (pale sandy beige with a slight golden warmth, never yellow, orange or white), with the natural darker roots and shadows showing in the small gaps between the curls. Sharp, crisp, in-focus individual curls like in a real photo, not a fuzzy or felt-like cap. Keep exactly the same short length, the same rounded outline and the same hairline; do not change the forehead, eyebrows, beard, skin, face, glasses, clothes or background.",
    "Silver": lifted("silver grey"),
  },

  hair: {
    "Volume": "give the hair more volume and body, same style and colour.",
    "Smooth": "make the hair smooth, sleek and frizz-free, same style and colour.",
    "Fuller": "make the hairline and hair look fuller and denser.",
  },
};

const DEFAULT_MODEL = "gpt-image-2.5-sunburst";
const DEFAULT_VISION_MODEL = "gpt-4.1-mini";
const CLASSIFY_PROMPT =
  "This is a face crop from a photo opened in a photo editor. The editor has two tool trays: a masculine one " +
  "(beards, short haircuts) and a feminine one (makeup, long hairstyles). Based only on the visible gender presentation " +
  "of the main face, pick the tray that most likely suits it. Reply with JSON only: " +
  '{"presentation":"male"|"female"|"unknown","confidence":number between 0 and 1}. Use "unknown" if there is no clear face.';
const MAX_BYTES = 6 * 1024 * 1024;
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

function b64ToBytes(b64: string): Uint8Array {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const key = Deno.env.get("FACECARD_OPENAI_API_KEY") ?? Deno.env.get("OPENAI_API_KEY");

  if (req.method === "GET") {
    // Health + catalogue (lets the app check the server is reachable/configured).
    const catalogue = Object.fromEntries(Object.entries(CATALOGUE).map(([k, v]) => [k, Object.keys(v)]));
    let imageModels: string[] | undefined;
    if (key && new URL(req.url).searchParams.has("models")) {
      const r = await fetch("https://api.openai.com/v1/models", { headers: { Authorization: `Bearer ${key}` } });
      const m = await r.json().catch(() => ({}));
      const ids: string[] = (m?.data ?? []).map((x: { id: string }) => x.id).sort();
      imageModels = new URL(req.url).searchParams.get("models") === "all" ? ids : ids.filter((id) => /image|dall/i.test(id));
    }
    return json({ ok: true, configured: !!key, model: Deno.env.get("FACECARD_IMAGE_MODEL") ?? DEFAULT_MODEL, imageModels, catalogue });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  let body: { image?: string; mask?: string; effect?: string; option?: string; size?: string; task?: string; provider?: string };
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid JSON body." }, 400);
  }
  // Hair colour: one OpenAI edit per shade (the app keeps the haircut and corrects the shade).
  // provider "replicate" (or FACECARD_HAIR_PROVIDER=replicate) uses the older Kontext bleach.
  const hairViaOpenAI = body.effect === "hairColors" &&
    (body.provider ?? Deno.env.get("FACECARD_HAIR_PROVIDER") ?? "openai") !== "replicate";
  if ((body.effect !== "hairColors" || hairViaOpenAI) && !key) return json({ error: "AI server is not configured (missing OpenAI key)." }, 503);
  if (body.task === "classify") return classify(key!, body.image);
  const { image, effect, option } = body;
  if (!image || !effect || !option) return json({ error: "image, effect and option are required." }, 400);
  if (effect === "hairColors" && !hairViaOpenAI) return bleach(image);
  const instruction = CATALOGUE[effect]?.[option];
  if (!instruction) return json({ error: `Unknown effect ${effect}/${option}.` }, 400);

  let bytes: Uint8Array;
  try {
    bytes = b64ToBytes(image);
  } catch {
    return json({ error: "image must be base64-encoded JPEG or PNG." }, 400);
  }
  if (bytes.length > MAX_BYTES) return json({ error: "Image too large (max 6 MB)." }, 413);

  const allowedSizes = ["1024x1024", "1024x1536", "1536x1024"];
  const size = allowedSizes.includes(body.size ?? "") ? body.size! : "1024x1536";
  const isPng = bytes[0] === 0x89 && bytes[1] === 0x50;

  const form = new FormData();
  form.append("model", Deno.env.get("FACECARD_IMAGE_MODEL") ?? DEFAULT_MODEL);
  form.append("prompt", IDENTITY + instruction);
  form.append("size", size);
  // Fine textures (small curls) need the model's high quality; everything else stays fast.
  const quality = HIGH_QUALITY.has(option) ? "high" : (Deno.env.get("FACECARD_IMAGE_QUALITY") ?? "medium");
  form.append("quality", quality);
  // JPEG keeps the reply ~10x smaller than PNG, so it downloads fast on mobile.
  form.append("output_format", "jpeg");
  form.append("output_compression", "90");
  if (Deno.env.get("FACECARD_INPUT_FIDELITY")) form.append("input_fidelity", Deno.env.get("FACECARD_INPUT_FIDELITY")!);
  form.append("image", new Blob([bytes], { type: isPng ? "image/png" : "image/jpeg" }), isPng ? "photo.png" : "photo.jpg");

  const started = Date.now();
  const res = await fetch("https://api.openai.com/v1/images/edits", {
    method: "POST",
    headers: { Authorization: `Bearer ${key}` },
    body: form,
  });
  const out = await res.json().catch(() => ({}));
  if (!res.ok) {
    console.error("openai error", res.status, out?.error?.message);
    const msg = res.status === 401
      ? "The AI server's OpenAI key is invalid. Set a valid FACECARD_OPENAI_API_KEY secret in Supabase."
      : out?.error?.message ?? `Upstream error ${res.status}`;
    const status = res.status === 400 ? 422 : 502;
    return json({ error: msg }, status);
  }
  const b64 = out?.data?.[0]?.b64_json;
  if (!b64) return json({ error: "No image returned." }, 502);
  return json({ image: b64, effect, option, ms: Date.now() - started });
});

// Suggests which tool tray (male/female interface) fits the face in a small crop.
// Uses a cheap vision model at low detail; nothing is stored.
async function classify(key: string, image?: string) {
  if (!image) return json({ error: "image is required." }, 400);
  if (image.length > 1024 * 1024) return json({ error: "Image too large for classify (max ~768 KB)." }, 413);
  const res = await fetch("https://api.openai.com/v1/chat/completions", {
    method: "POST",
    headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: Deno.env.get("FACECARD_VISION_MODEL") ?? DEFAULT_VISION_MODEL,
      response_format: { type: "json_object" },
      messages: [{
        role: "user",
        content: [
          { type: "text", text: CLASSIFY_PROMPT },
          { type: "image_url", image_url: { url: `data:image/jpeg;base64,${image}`, detail: "low" } },
        ],
      }],
    }),
  });
  const out = await res.json().catch(() => ({}));
  if (!res.ok) {
    console.error("openai classify error", res.status, out?.error?.message);
    return json({ error: out?.error?.message ?? `Upstream error ${res.status}` }, 502);
  }
  let parsed: { presentation?: string; confidence?: number } = {};
  try {
    parsed = JSON.parse(out?.choices?.[0]?.message?.content ?? "{}");
  } catch { /* fall through to unknown */ }
  const p = parsed.presentation;
  const presentation = p === "male" || p === "female" ? p : "unknown";
  const confidence = typeof parsed.confidence === "number" ? Math.max(0, Math.min(1, parsed.confidence)) : 0;
  return json({ presentation, confidence });
}

// Hair colour: one bleached base per photo. FLUX Kontext edits in place (same framing, same haircut),
// unlike a full regeneration; the app clips it to the original hair outline and tones it to each
// shade on the device, so every shade keeps the exact haircut and only one AI call is needed.
const BLEACH_PROMPT =
  "Bleach the hair to a light golden blonde, like a real salon bleach job with natural matte texture and " +
  "slightly deeper roots. Change only the hair colour. Keep the exact same haircut and its full size and volume: " +
  "same outline, same hair length, same hairline, same curl pattern; do not trim, shrink or tidy the hair. Keep the " +
  "same face, skin, beard, clothes, background, pose and framing.";

async function bleach(image: string) {
  const token = Deno.env.get("FACECARD_REPLICATE_API_TOKEN") ?? Deno.env.get("REPLICATE_API_TOKEN");
  if (!token) return json({ error: "Hair colour AI is not configured (missing Replicate token)." }, 503);
  let bytes: Uint8Array;
  try {
    bytes = b64ToBytes(image);
  } catch {
    return json({ error: "image must be base64-encoded JPEG or PNG." }, 400);
  }
  if (bytes.length > MAX_BYTES) return json({ error: "Image too large (max 6 MB)." }, 413);
  const mime = bytes[0] === 0x89 && bytes[1] === 0x50 ? "image/png" : "image/jpeg";
  const started = Date.now();
  const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };
  let pred = await fetch(`https://api.replicate.com/v1/models/${Deno.env.get("FACECARD_HAIR_MODEL") ?? "black-forest-labs/flux-kontext-pro"}/predictions`, {
    method: "POST",
    headers: { ...headers, Prefer: "wait=55" },
    body: JSON.stringify({
      input: {
        prompt: BLEACH_PROMPT,
        input_image: `data:${mime};base64,${image}`,
        aspect_ratio: "match_input_image",
        output_format: "jpg",
        safety_tolerance: 2,
      },
    }),
  }).then((r) => r.json()).catch(() => ({}));
  for (let i = 0; i < 40 && pred?.id && ["starting", "processing"].includes(pred.status); i++) {
    await new Promise((r) => setTimeout(r, 1500));
    pred = await fetch(`https://api.replicate.com/v1/predictions/${pred.id}`, { headers }).then((r) => r.json()).catch(() => pred);
  }
  const url = Array.isArray(pred?.output) ? pred.output[0] : pred?.output;
  if (pred?.status !== "succeeded" || typeof url !== "string") {
    console.error("replicate error", pred?.status, pred?.error ?? pred?.detail);
    return json({ error: pred?.error ?? pred?.detail ?? "Hair colour AI failed." }, 502);
  }
  const img = new Uint8Array(await (await fetch(url)).arrayBuffer());
  let bin = "";
  for (let i = 0; i < img.length; i += 0x8000) bin += String.fromCharCode(...img.subarray(i, i + 0x8000));
  return json({ image: btoa(bin), effect: "hairColors", option: "Bleach", ms: Date.now() - started });
}
