# Facecard (iOS)

Native SwiftUI photo & face editor for iPhone (iOS 17+).

- `project.yml` – XcodeGen spec (run `xcodegen generate` to create `Facecard.xcodeproj`).
- `Facecard/Processing` – on-device Core Image + Vision engine (retouch, heal, makeup, hair color, reshape, filters, adjustments, glow, backgrounds, blur, crop).
- `Facecard/Services/AIClient.swift` – calls the `facecard-ai` Supabase Edge Function (source in `server/facecard-ai`) for AI tools (beards, hairstyles, age, smiles, glasses, headshots, remover…). No secret keys ship in the app.
- `FacecardTests` – unit tests.

CI: `.github/workflows/ios.yml` builds, runs the tests on a simulator, and uploads an unsigned `Facecard.ipa` (Payload/Facecard.app zipped) for sideloading.

## AI server

Deploy `server/facecard-ai/index.ts` as the Supabase Edge Function `facecard-ai` (JWT verification on). It needs a valid
OpenAI key in the secret `FACECARD_OPENAI_API_KEY` (falls back to `OPENAI_API_KEY`). Optional: `FACECARD_IMAGE_MODEL`
(default `gpt-image-2.5-sunburst`), `FACECARD_IMAGE_QUALITY` (default `medium`) and `FACECARD_INPUT_FIDELITY` (only for models that support it). `FACECARD_VISION_MODEL` (default `gpt-4.1-mini`) picks the model that suggests the Male/Female tool set from a small face crop (`{"task":"classify"}`).
