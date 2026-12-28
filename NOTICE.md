# Component notices

- FlowFrame code, icon and generated layouts are distributed under AGPL-3.0-only. The complete text is in LICENSE.
- Each bundled Google Fonts family is accompanied by its own SIL Open Font License and copyright notice in assets/fonts. The app includes these in the License screen. The source catalog lives at https://github.com/google/fonts/tree/main/ofl. The checked-in font files are authoritative for builds.
- The offline U²-Net small model is u2netp.onnx from https://github.com/danielgatis/rembg/releases/tag/v0.0.0. The research project is https://github.com/xuebinqin/U-2-Net. Credit Qin et al., U²-Net, Pattern Recognition 2020. See upstream notices for code and model terms.
- FFmpegKit minimal GPL, FFmpeg and x264 are native dependencies of video export. Preserve upstream notices and corresponding source when distributing. See https://github.com/sk3llo/ffmpeg_kit_flutter and https://ffmpeg.org/legal.html. Verify distribution obligations for the target platform before release.
- Flutter and package notices are available through About → View licenses. pubspec.lock and server/uv.lock identify resolved versions. Optional AI weights are obtained separately by the host operator and are not bundled in the mobile app.
309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8  assets/u2netp.onnx
