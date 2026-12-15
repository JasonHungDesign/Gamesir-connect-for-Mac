#!/usr/bin/env python3
"""Import Windows cover assets referenced by the identity catalog; no HID data or executables."""
import argparse
import hashlib
import json
import shutil
import struct
from pathlib import Path

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('controllers', type=Path, help='Windows assets/controllers directory')
args = parser.parse_args()
identities = json.loads((root / 'Resources/controller-identities.json').read_text())['identities']
records = []
# Keep relative Windows folder names: firmware theme IDs must not be inferred from filenames.
for folder in sorted({i['assetsFolder'] for i in identities if i.get('assetsFolder')}):
    relative = Path(folder)
    if relative.is_absolute() or '..' in relative.parts:
        raise ValueError('Invalid catalog asset path')
    source = args.controllers / relative / 'Cover.png'
    data = source.read_bytes()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError(f'Not a PNG: {source}')
    width, height = struct.unpack('>II', data[16:24])
    destination = root / 'Resources/ControllerArt' / relative
    destination.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination / 'front.png')
    (destination / 'parts.json').write_text(json.dumps({'front': {
        'width': width, 'height': height, 'parts': []}}, indent=2) + '\n')
    records.append({'folder': folder, 'source': f'{folder}/Cover.png',
                    'sha256': hashlib.sha256(data).hexdigest(), 'width': width, 'height': height})
(root / 'Resources/ControllerArt/manifest.json').write_text(json.dumps({
    'source': 'Windows GameSir Connect 1.14.5 assets/controllers',
    'notice': 'GameSir assets; see README intellectual property notice. Front covers only; no guessed hotspots.',
    'assets': records}, indent=2) + '\n')
print(f'Imported {len(records)} covers')
