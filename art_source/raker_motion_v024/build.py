"""Raker v024 build: heavy gaits and the alert clip on the v023 model + export.

    blender --background --factory-startup art_source/raker_motion_v023/raker_motion_v023.blend \
        --python-exit-code 1 --python art_source/raker_motion_v024/build.py [-- --no-install]

Writes the export and report under .godot/raker-motion-v024/ and (unless
--no-install) assets/models/raker/raker.glb. The scripts are the source; the
.blend is rebuilt from v023 on demand and stays in the work folder.
"""
import importlib.util
import json
import sys
from pathlib import Path

import bpy

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
WORK = ROOT / '.godot' / 'raker-motion-v024'
V023 = ROOT / 'art_source' / 'raker_motion_v023'
sys.path[:0] = [str(HERE), str(V023)]
import author_gait  # noqa: E402

spec = importlib.util.spec_from_file_location('raker_v023_build', V023 / 'build.py')
v023 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(v023)

STANDING_HEIGHT = 2.616   # enemies/raker.gd
CLIPS = {*author_gait.GAITS, 'idle', 'alert'}


def main():
    arguments = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    WORK.mkdir(parents=True, exist_ok=True)
    scene = bpy.data.scenes['RAKER_MOTION_V023']
    scene.name = 'RAKER_MOTION_V024'
    rig = bpy.data.objects['Motion023_Rig']
    mesh = bpy.data.objects['Motion023_Mesh']
    rig.name, mesh.name = 'Motion024_Rig', 'Motion024_Mesh'
    bpy.context.window.scene = scene
    scene.render.fps = author_gait.FPS
    report = {'clips': {}}
    author_gait.author(scene, rig, report['clips'])
    report['geometry'] = v023.geometry(scene, rig, mesh, CLIPS)
    print('GEOMETRY', json.dumps(report['geometry']))
    authored = WORK / 'authored.glb'
    v023.export(scene, rig, mesh, authored)
    bpy.data.libraries.write(str(WORK / 'raker_motion_v024.blend'), {scene}, fake_user=True, compress=True)
    for name, clip in report['clips'].items():
        assert clip['max_ankle_error_m'] < 0.004, (name, 'leg overreaches', clip)
        measured = report['geometry'][name]
        assert measured['min_sole_z'] > -0.012, (name, 'foot below ground', measured)
        assert measured['max_head_z'] * v023.MODEL_SCALE < STANDING_HEIGHT, (name, 'standing clearance', measured)
    if '--no-install' not in arguments:
        target = ROOT / 'assets' / 'models' / 'raker' / 'raker.glb'
        report['install'] = v023.install(authored, target, target, added={'alert'})
    (WORK / 'build-report.json').write_text(json.dumps(report, indent=2))
    print('BUILD', json.dumps(report))


main()
