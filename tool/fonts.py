"""Fetch OFL families once. Font files and individual license texts ship with the app."""
import concurrent.futures
import json
from pathlib import Path
import urllib.request

families = """BebasNeue Anton ArchivoBlack AbrilFatface AmaticSC Barlow Caveat Comfortaa CormorantGaramond DancingScript DMSerifDisplay Fraunces Fredoka GreatVibes IndieFlower JosefinSans Lora Manrope Montserrat Outfit Pacifico PlayfairDisplay Poppins Quicksand Righteous Sacramento SpaceGrotesk SpaceMono Syne Unbounded""".split()

def fetch(family):
    slug = family.lower()
    out = Path('assets/fonts') / family
    out.mkdir(exist_ok=True)
    base = 'https://api.github.com/repos/google/fonts/contents/ofl/' + slug
    if (out/'font.ttf').exists() and (out/'OFL.txt').exists():
        return
    try:
        data = json.load(urllib.request.urlopen(base))
        font = next(i for i in data if i['name'].endswith('.ttf') and ('Regular' in i['name'] or ('[' in i['name'] and 'Italic' not in i['name'])))
        license_file = next(i for i in data if i['name']=='OFL.txt')
        for name, item in [('OFL.txt',license_file),('font.ttf',font)]:
            b=urllib.request.urlopen(item['download_url']).read()
            assert len(b)>1000
            (out/name).write_bytes(b)
    except Exception as e:
        print(family,repr(e))

if __name__ == '__main__':
    with concurrent.futures.ThreadPoolExecutor(5) as pool:
        list(pool.map(fetch,families))
