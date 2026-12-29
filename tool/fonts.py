"""Fetch OFL families once. Font files and individual licenses ship with the app."""

import concurrent.futures
import json
from pathlib import Path
from urllib.request import urlopen

families = """BebasNeue Anton ArchivoBlack AbrilFatface AmaticSC Barlow Caveat Comfortaa CormorantGaramond DancingScript DMSerifDisplay Fraunces Fredoka GreatVibes IndieFlower JosefinSans Lora Manrope Montserrat Outfit Pacifico PlayfairDisplay Poppins Quicksand Righteous Sacramento SpaceGrotesk SpaceMono Syne Unbounded""".split()


def fetch(family):
    out = Path("assets/fonts") / family
    targets = (out / "font.ttf", out / "OFL.txt")
    if all(path.is_file() and path.stat().st_size > 1000 for path in targets):
        return
    with urlopen("https://api.github.com/repos/google/fonts/contents/ofl/" + family.lower(), timeout=30) as response:
        files = json.load(response)
    font = next(item for item in files if item["name"].endswith(".ttf") and (
        "Regular" in item["name"] or ("[" in item["name"] and "Italic" not in item["name"])
    ))
    license_file = next(item for item in files if item["name"] == "OFL.txt")
    contents = []
    for item in (font, license_file):
        with urlopen(item["download_url"], timeout=30) as response:
            data = response.read(20 * 1024 * 1024 + 1)
        if not 1000 < len(data) <= 20 * 1024 * 1024:
            raise ValueError("Unexpected font or license size")
        contents.append(data)
    out.mkdir(parents=True, exist_ok=True)
    for path, data in zip(targets, contents):
        temp = path.with_suffix(".tmp")
        temp.write_bytes(data)
        temp.replace(path)


if __name__ == "__main__":
    with concurrent.futures.ThreadPoolExecutor(5) as pool:
        downloads = {pool.submit(fetch, family): family for family in families}
        failed = []
        for task in concurrent.futures.as_completed(downloads):
            try:
                task.result()
            except Exception as error:
                failed.append(downloads[task])
                print(f"{downloads[task]}: {error}")
    if failed:
        raise SystemExit("Font setup incomplete for " + ", ".join(sorted(failed)))
