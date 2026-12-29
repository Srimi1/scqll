from fonts import families
from pathlib import Path

manifest = Path('pubspec.yaml')
base, marker, _ = manifest.read_text().partition('    - assets/fonts/')
if not marker:
    raise SystemExit('Could not find the bundled font assets in pubspec.yaml')
notices = ''.join(f'    - assets/fonts/{family}/OFL.txt\n' for family in families)
fonts = ''.join(
    f'    - family: {family}\n      fonts:\n        - asset: assets/fonts/{family}/font.ttf\n'
    for family in families
)
manifest.write_text(base + notices + '  fonts:\n' + fonts)
Path('lib/fonts.dart').write_text(f'const fonts = {families};\n')
