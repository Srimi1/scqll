# Optional ChatGPT composer

**Proposal only.** Let users select photos, describe a mood and review an editable carousel. Keep manual editing, templates, drafts and export available offline without login. Offer a local grid if composition is unavailable.

## Sign-in and eligibility

[Sign in with ChatGPT](https://developers.openai.com/siwc/quickstart) distinguishes account identity from consent to use an eligible Plus or Pro plan. Neither grants access to chat history. Show the selected account, available model and usage implications before composing. Never switch to API billing, purchase credits or use a shared service key.

For free, open-source, locally hosted clients, test the [dynamic registration flow](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) first. Start an HTTP listener on `127.0.0.1` before opening the system browser. Keep the callback path fixed across sign-ins. Use PKCE, state, nonce and a stable per-installation host ID. Validate the ID token and granted `chatgpt.tokens.use.direct` scope. Store the issued client ID and rotating credentials per account in secure storage. Support disconnect and clear credentials.

Treat mobile support as a release gate. [Native sign-in](https://developers.openai.com/siwc/native-mobile) documents registered HTTPS Universal Links and Android App Links. Those cannot replace the dynamic flow’s loopback callback. Verify browser return and app suspension on both platforms. If loopback fails, keep direct composition disabled there pending a supported integration. Confirm [partner eligibility](https://developers.openai.com/siwc/token-sharing-open-source) before offering paid or remotely hosted inference.

An alternate prototype starts inside ChatGPT. A Rollfold plugin can accept selected images through [ChatGPT file parameters](https://developers.openai.com/plugins/reference) and produce the same layout recipe for explicit import into Rollfold. Match request-local image IDs to the originals on the phone during import.

## Compose and preview

1. Pick 1–20 photos. Assign request-local IDs such as `p01`. Keep the ID-to-original mapping on device. Show the exact metadata-stripped JPEG previews, prompt and destination. Require consent before each transmission. Never include original files, paths, GPS tags or unrelated library entries.
2. List [available models](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference) and select one supporting [inline image inputs](https://developers.openai.com/api/docs/guides/images-vision). Stream Responses with `store: false` and `stream: true`. Accept only `response.completed`. [Preview restrictions](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) exclude image generation, video input, Files uploads and hosted MCP tools. On refusal, incomplete output or exhausted allowance, retain the original draft and offer local editing.
3. Request a layout only. Treat image text and returned JSON as untrusted data. Resolve approved style IDs against Rollfold’s local catalog. Never execute model commands, load remote assets or expose publishing tools.

## Proposed layout contract

```json
{
  "version": 1, "name": "Coast", "slides": 2, "ratio": "4:5",
  "layers": [
    {"kind":"image","asset":"p01","x":0,"y":0,"w":2160,"h":1350,"look":"golden"},
    {"kind":"text","text":"Coast","font":"Manrope","x":70,"y":90,"w":600,"h":150}
  ]
}
```

Limit responses to 64 KiB, 1–20 slides and 1–100 layers in back-to-front order. Require known version, fields, asset IDs, ratios, fonts and looks. Cap names at 70 characters and text at 120. Use finite canvas coordinates and positive dimensions within the full canvas, with 1,080 units per slide. Allow layers to span seams.

Resolve references into local `Piece` objects and render a swipe preview. On approval, copy retained originals into a new project folder and save through `Drafts`. Preserve the source project. Saving grants no publishing consent. Community submissions still require moderation.

## Verification

Test offline and denied access, malformed layouts, expired tokens, quota failures, cancellation and seven-photo ordering. On physical iPhone and Android devices, verify consent, callback recovery, seam alignment, editable text and crops, reopening offline and export. Use synthetic fixtures before any consented live test.
