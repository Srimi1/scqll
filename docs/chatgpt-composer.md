# Escape AI Mode pilot

AI Mode is visible in debug builds on macOS, iOS and Android. Use macOS debug
as the testbed and `--dart-define=ESCAPE_AI_PILOT=true` for signed phone pilots.
Enable it in a release after testing the login and export flow on both physical
phone platforms. Existing drafts, editing and exports can be used offline.

## Compose a carousel

1. Open **AI Mode** and choose **Continue with ChatGPT**. Grant plan usage from
   an eligible account or workspace and return to Escape when the browser
   finishes. The app stores the connection in platform secure storage.
2. Pick up to 20 still photos and add optional design direction. The preview
   tiles show the resized, metadata-stripped images sent to OpenAI when you
   choose **Send to ChatGPT**. Escape keeps the originals in the draft.
3. Swipe through the proposal and choose **Open editor**. Use **Ask AI** in
   the project's menu to revise a compatible photo draft. Enable **Keep cover**
   when you want to protect the first slide. Apply the preview as one undoable
   change.
4. Use **Export** for numbered 1080 × 1350 JPEGs. Save them to your photo
   library and select them in sequence when creating the Instagram post.

Composition uses [ChatGPT plan usage](https://developers.openai.com/siwc/token-sharing-open-source)
over the public Responses API with a model from your account. Login uses the
[documented local callback](https://developers.openai.com/siwc/token-sharing-open-source/sign-in).
If the callback fails during browser handoff on a phone, leave the release
flag off and verify a supported mobile flow with plan usage. Use **Manage
usage** to inspect allowances or reconnect after revoked access. **Use local
layout** creates a draft without sending photos to ChatGPT.

## Generate a photo edit

Configure [Escape's private image server](../server/README.md#openai-image-edits)
and sign in from **Community** on each device once. In the editor, select a photo
and choose **Generate edit**. Pick **Replace background** for subject cutout or
**Brush a region** for a smaller change. Mark the area, review the preview, and
approve the separately billed request. A model-suggested background edit is
available in the project menu when the composition includes one.

The worker uses the [OpenAI Images API](https://developers.openai.com/api/reference/resources/images/methods/edit).
It composites the generated region with the input photo and returns a new
local layer asset. The saved original remains available for undo and reuse.
Reopen **Generate edit** on the same photo to recover an approved request after
leaving the progress screen. If OpenAI did not confirm a result, check API
usage before approving another attempt.
