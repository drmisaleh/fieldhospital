"""Release web build for field deployment.

    python3 tool/build_web.py [extra flutter build args, e.g. --base-href /emr/]

Runs `flutter build web --release --wasm --no-web-resources-cdn`, so the
rendering engine is served from our own host rather than www.gstatic.com,
then fixes up build/web/assets/FontManifest.json, which flutter gives no
switch for:

- lucide_icons_flutter declares six weighted fonts (Lucide100..Lucide600)
  beside the default one. Flutter web downloads every manifest font before the
  first frame, so they cost ~950 KB compressed for icons we never draw. They
  are dropped from the manifest and the build. If lib/ ever uses a weighted
  icon (LucideIcons.x100 and friends) the build refuses instead.
- With no "Roboto" family in the manifest, the engine fetches its default
  font from fonts.gstatic.com at startup. A Roboto Regular from tool/web_fonts
  is registered instead. It goes into the web build only: declaring it in
  pubspec.yaml would shadow the system Roboto on Android.

The engine still goes to fonts.gstatic.com for fallback glyphs no bundled font
covers (Arabic, emoji), but only when such text is on screen.
"""
import json, re, shutil, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WEB = ROOT / 'build' / 'web'
ASSETS = WEB / 'assets'
MANIFEST = ASSETS / 'FontManifest.json'
WEIGHTED = re.compile(r'packages/lucide_icons_flutter/Lucide[1-6]00')
ROBOTO_SRC = ROOT / 'tool' / 'web_fonts'
ROBOTO_ASSET = 'web_fonts/Roboto-Regular.ttf'


def lucide_source():
    config = json.loads((ROOT / '.dart_tool' / 'package_config.json').read_text())
    pkg = next(p for p in config['packages'] if p['name'] == 'lucide_icons_flutter')
    return Path(pkg['rootUri'].removeprefix('file://')) / 'lib' / 'lucide_icons.dart'


def check_no_weighted_icons():
    """Refuse to strip fonts the app draws with."""
    weighted = set(re.findall(
        r"static const IconData (\w+) = const IconData\(\d+,\s*fontFamily: 'Lucide[1-6]00'",
        lucide_source().read_text()))
    used = {}
    for path in sorted((ROOT / 'lib').rglob('*.dart')):
        for name in re.findall(r'LucideIcons\.(\w+)', path.read_text()):
            if name in weighted:
                used.setdefault(name, path.relative_to(ROOT))
    if used:
        for name, path in sorted(used.items()):
            print(f'  LucideIcons.{name} in {path}', file=sys.stderr)
        sys.exit('Weighted Lucide icons are in use, so their fonts cannot be '
                 'stripped. Use the default-weight icon or drop the strip step.')


def fix_font_manifest():
    families = json.loads(MANIFEST.read_text())
    kept = []
    for family in families:
        if WEIGHTED.fullmatch(family['family']):
            for font in family['fonts']:
                (ASSETS / font['asset']).unlink(missing_ok=True)
            print(f"  dropped {family['family']}")
        else:
            kept.append(family)
    if not any(f['family'] == 'Roboto' for f in kept):
        dest = ASSETS / 'web_fonts'
        dest.mkdir(exist_ok=True)
        for f in ROBOTO_SRC.iterdir():
            shutil.copy2(f, dest / f.name)
        kept.append({'family': 'Roboto', 'fonts': [{'asset': ROBOTO_ASSET}]})
        print('  registered bundled Roboto')
    MANIFEST.write_text(json.dumps(kept))


def main():
    check_no_weighted_icons()
    subprocess.run(['flutter', 'build', 'web', '--release', '--wasm',
                    '--no-web-resources-cdn', *sys.argv[1:]], cwd=ROOT, check=True)
    print('Fixing FontManifest.json')
    fix_font_manifest()


if __name__ == '__main__':
    main()
