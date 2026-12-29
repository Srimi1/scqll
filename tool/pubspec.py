from fonts import families
from pathlib import Path
Path('pubspec.yaml').write_text("""name: flowframe
description: A local-first carousel studio for iPhone, Android and Mac.
version: 0.1.1+2
publish_to: none
environment:
  sdk: '>=3.11.0 <4.0.0'
dependencies:
  flutter:
    sdk: flutter
  material_ui: ^1.14.0
  flutter_riverpod: ^3.2.0
  drift: ^2.31.0
  sqlite3: ^3.1.0
  path_provider: ^2.1.5
  image_picker: ^1.2.1
  share_plus: ^13.0.0
  gal: ^3.0.2
  image: ^4.5.4
  video_player: ^2.11.0
  ffmpeg_kit_flutter_new_min_gpl: ^4.0.2
  flutter_onnxruntime: ^1.10.0
  url_launcher: ^6.3.2
  flutter_secure_storage: ^10.0.0
  http: ^1.5.0
  file_selector: ^1.1.0
dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^6.0.0
flutter:
  uses-material-design: true
  assets:
    - assets/u2netp.onnx
    - assets/studio/rollfold.png
    - assets/studio/editorial-atlas.jpg
    - assets/studio/alpine-panorama.jpg
    - LICENSE
""" + ''.join(f'    - assets/fonts/{f}/OFL.txt\n' for f in families) + '  fonts:\n' + ''.join(f'    - family: {f}\n      fonts:\n        - asset: assets/fonts/{f}/font.ttf\n' for f in families))
Path('lib/fonts.dart').write_text(f'const fonts = {families};\n')
