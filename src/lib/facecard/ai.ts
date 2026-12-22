import { aiSize } from "./catalog";

/**
 * The Facecard AI server (a Supabase Edge Function). It holds the AI key; the app only sends
 * the project's public (publishable) anon key, which is safe to ship in browser code.
 */
export const AI_ENDPOINT = "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/facecard-ai";
export const AI_PUBLIC_KEY =
  "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InF4aWNtYnFxeWVkdGdnYW93dnJyIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTQxNTM1MDAsImV4cCI6MjEwOTcyOTUwMH0.-Maqm6RtG8nLqHyNa1OPo1kE5yQbgYOwlYatvZsHeV0";

export interface EditRequest {
  image: string;
  effect: string;
  option: string;
  size: string;
}

export function makeRequest(
  jpegBase64: string,
  width: number,
  height: number,
  effect: string,
  option: string,
) {
  const body: EditRequest = { image: jpegBase64, effect, option, size: aiSize(width, height) };
  return {
    url: AI_ENDPOINT,
    init: {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${AI_PUBLIC_KEY}`,
        apikey: AI_PUBLIC_KEY,
      },
      body: JSON.stringify(body),
    } satisfies RequestInit,
  };
}

/** Returns the edited image (base64 JPEG) or throws an error with a readable message. */
export function parseResponse(status: number, payload: unknown): string {
  const p = (payload ?? {}) as { image?: unknown; error?: unknown };
  if (status >= 200 && status < 300 && typeof p.image === "string" && p.image.length > 0)
    return p.image;
  if (typeof p.error === "string" && p.error) throw new Error(p.error);
  throw new Error("The AI server returned an unexpected response.");
}

export async function aiEdit(
  jpegBase64: string,
  width: number,
  height: number,
  effect: string,
  option: string,
  signal?: AbortSignal,
): Promise<string> {
  if (typeof navigator !== "undefined" && navigator.onLine === false) {
    throw new Error("You're offline. AI tools need an internet connection.");
  }
  const { url, init } = makeRequest(jpegBase64, width, height, effect, option);
  const res = await fetch(url, signal ? { ...init, signal } : init);
  const payload = await res.json().catch(() => null);
  return parseResponse(res.status, payload);
}
