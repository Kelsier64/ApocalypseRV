# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Offline checks of the queue workflow: no HTTP requests, no Godot, no game edits."""
import json
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from PIL import Image

import asset
import generate
import prepare_prop as prop

SCENE = """[gd_scene load_steps=5 format=3]

[ext_resource type="Script" path="res://props/item.gd" id="item"]
[ext_resource type="Texture2D" path="res://wear.png" id="wear"]

[sub_resource type="BoxShape3D" id="shape"]
size = Vector3(1, 1, 1)

[sub_resource type="StandardMaterial3D" id="paint"]
albedo_texture = ExtResource("wear")

[sub_resource type="BoxMesh" id="mesh"]
material = SubResource("paint")

[node name="Crate" type="RigidBody3D"]
script = ExtResource("item")

[node name="Collision" type="CollisionShape3D" parent="."]
shape = SubResource("shape")

[node name="Visuals" type="Node3D" parent="."]

[node name="Model" type="Node3D" parent="Visuals"]
scale = Vector3(1, 1, 0.6)

[node name="Body" type="MeshInstance3D" parent="Visuals/Model"]
mesh = SubResource("mesh")

[node name="Knob" type="MeshInstance3D" parent="Visuals/Model/Body"]
mesh = SubResource("mesh")

[node name="Grip" type="Marker3D" parent="."]
"""
QUEUE = '''# Header stays.
style = "Shared style."

[crate]
scene = "props/crate.tscn"
size = [1, 2, 3]
offset = [0, 0.5, 0]
triangles = 5000
look = "A crate."

[other]
scene = "props/crate.tscn"
size = [1, 1, 1]
triangles = 5000
look = "Another."
'''


class AssetTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.repo = Path(temp.name)
        self.write("props/crate.tscn", SCENE)
        self.write(asset.QUEUE, QUEUE)
        self.write(asset.ICONS, '"res://props/crate.tscn": preload("res://assets/inventory/crate.png"),\n')

    def write(self, name, text):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8", newline="\n")

    def reference(self, name="crate", box=(10, 10, 90, 90)):
        image = Image.new("RGBA", (100, 100))
        image.paste((120, 130, 140, 255), box)
        path = asset.work(self.repo, name) / "reference.png"
        path.parent.mkdir(parents=True, exist_ok=True)
        image.save(path)
        return path

    def job(self, run, digest, state):
        folder = asset.work(self.repo, "crate") / run / "generation"
        folder.mkdir(parents=True)
        generate.save(folder / "job.json", {"reference_sha256": digest, "state": state})
        return folder

    def test_scene_swap_keeps_gameplay_and_drops_old_visuals(self):
        text = prop.wrapper_bytes(SCENE.encode(), "crate", (0, 0.5, 0)).decode()
        for gone in ("wear", "paint", "BoxMesh", 'name="Body"', "Knob", "scale", "load_steps"):
            self.assertNotIn(gone, text)
        for kept in ('id="item"', 'id="shape"', 'name="Collision"', 'name="Grip"'):
            self.assertIn(kept, text)
        self.assertIn('parent="Visuals"]\nposition = Vector3(0, 0.5, 0)\n\n[node name="Asset" parent="Visuals/Model"', text)
        self.assertEqual(prop.wrapper_bytes(SCENE.replace("\n", "\r\n").encode(), "crate", (0, 0.5, 0)).decode(), text.replace("\n", "\r\n"))
        with self.assertRaisesRegex(ValueError, "Already integrated"):
            prop.wrapper_bytes(text.encode(), "crate")
        tied = SCENE + '\n[connection signal="hit" from="Visuals/Model/Body" to="." method="hit"]\n'
        with self.assertRaisesRegex(ValueError, "old visuals"):
            prop.wrapper_bytes(tied.encode(), "crate")

    def test_queue_rejects_bad_entries_and_removes_published_ones(self):
        style, entries = asset.load_queue(self.repo)
        self.assertEqual((style, list(entries), entries["crate"]["origin"]), ("Shared style.", ["crate", "other"], "center"))
        self.write(asset.QUEUE, asset.without_entry(QUEUE, "crate"))
        self.assertEqual(list(asset.load_queue(self.repo)[1]), ["other"])
        self.assertIn("# Header stays.", (self.repo / asset.QUEUE).read_text(encoding="utf-8"))
        for bad in (QUEUE.replace("size = [1, 2, 3]", "size = [1, 2]"), QUEUE.replace("triangles", "faces", 1),
                    QUEUE.replace("props/crate", "props/gone", 1)):
            self.write(asset.QUEUE, bad)
            with self.assertRaises(ValueError):
                asset.load_queue(self.repo)

    def test_blender_entries_wait_in_the_queue_but_never_reach_comfyui(self):
        self.write("props/plain.tscn", "[gd_scene format=3]\n")
        self.write(asset.QUEUE, QUEUE.replace("props/crate.tscn", "props/plain.tscn", 1).replace("[crate]", '[crate]\nmethod = "blender"'))
        _, entries = asset.load_queue(self.repo)
        self.assertEqual(asset.select(entries, ["other"]), ["other"])
        with self.assertRaisesRegex(ValueError, "Blender"):
            asset.select(entries, ["crate"])

    def test_check_prints_prompts_and_rejects_clipped_images(self):
        style, entries = asset.load_queue(self.repo)
        self.reference("other", box=(0, 10, 90, 90))
        result = asset.check(self.repo, style, entries, list(entries))
        self.assertEqual(result["missing"]["crate"]["prompt"], "A crate.\n\nShared style.")
        self.assertIn("edge", result["rejected"]["other"])
        self.reference("other")
        result = asset.check(self.repo, style, entries, list(entries))
        self.assertEqual(result["ready"], ["other"])
        self.assertTrue(Path(result["sheet"]).is_file())

    def test_runs_resume_by_reference(self):
        def pick(digest, fresh=False):
            return asset.generation_folder(self.repo, "crate", digest, fresh).parent.name
        self.assertEqual(pick("a"), "run-01")
        self.job("run-01", "a", "ART_REVIEW_REQUIRED")
        self.assertEqual((pick("a"), pick("b"), pick("a", True)), ("run-01", "run-02", "run-02"))
        self.job("run-02", "b", "NOT_SUBMITTED")
        self.assertEqual((pick("a"), pick("b")), ("run-01", "run-03"))
        self.job("run-03", "b", "SUBMISSION_UNKNOWN")
        self.assertEqual(pick("b"), "run-03")

    def test_lost_submission_is_recovered_not_repeated(self):
        folder = self.job("run-01", "a", "SUBMISSION_UNKNOWN")
        generate.save(folder / "job.json", {"backend": "http://127.0.0.1:1", "client_id": "me"})
        replies = {"/queue": {"queue_running": [[0, "id-1", {}, {"client_id": "me"}]], "queue_pending": []},
                   "/history?max_items=100": {"id-0": {"prompt": [0, "id-0", {}, {"client_id": "else"}]}}}
        with patch.object(generate.Client, "get", lambda _self, path: replies[path]), patch.object(generate, "reconcile") as reconcile:
            asset.recover(folder)
            reconcile.assert_called_once_with(folder, "id-1")
            replies["/queue"]["queue_running"] = []
            with self.assertRaisesRegex(ValueError, "--fresh"):
                asset.recover(folder)

    def test_fit_and_publish_deliver_everything(self):
        """A real model goes through the fit and the delivery; only the Godot render is faked."""
        reference = self.reference()
        folder = self.job("run-01", prop.sha(reference.read_bytes()), "ART_REVIEW_REQUIRED")
        real = Path(__file__).resolve().parents[3] / "assets/models/bunker_switchgear/bunker_switchgear.glb"
        shutil.copyfile(real, folder / "raw.glb")
        (self.repo / "assets/inventory").mkdir(parents=True)

        def render(args):
            for path in ["icon.png"] + [f"{mode}/{view}.png" for mode in ("textured", "clay") for view in asset.review.VIEWS]:
                (args.output / "source" / path).parent.mkdir(parents=True, exist_ok=True)
                Image.new("RGBA", (8, 8), (1, 2, 3, 255)).save(args.output / "source" / path)

        _, entries = asset.load_queue(self.repo)
        entries["crate"]["triangles"] = 50000  # Above the source count, so gltfpack is not needed.
        with patch.object(asset.review, "run", render):
            result = asset.fit(self.repo, "crate", entries["crate"], folder / "raw.glb", folder.parent, 90, reference)
        self.assertTrue(Path(result["sheet"]).is_file())
        doc, binary, _ = prop.decode(folder.parent / "fit-01/prepared/final.glb")
        for data in prop.image_bytes(doc, binary):
            self.assertLessEqual(max(Image.open(asset.BytesIO(data)).size), asset.TEXTURE_LIMIT)

        touched = asset.publish(self.repo, entries, ["crate"], "dent on the back.")
        for path in touched + ["assets/models/crate/crate.glb", "art_source/crate/reference.png", "art_source/crate/editable/crate.gltf"]:
            self.assertTrue((self.repo / path).exists(), path)
        self.assertIn("generated_model", (self.repo / "props/crate.tscn").read_text(encoding="utf-8"))
        self.assertIn("dent on the back.", (self.repo / "art_source/crate/README.md").read_text(encoding="utf-8"))
        self.assertEqual(json.loads((self.repo / "art_source/crate/model_parameters.json").read_text())["size_m"], [1, 2, 3])
        self.assertNotIn("[crate]", (self.repo / asset.QUEUE).read_text(encoding="utf-8"))

    def test_publish_refuses_a_reference_changed_after_review(self):
        self.reference()
        folder = self.job("run-01", "old", "ART_REVIEW_REQUIRED")
        (folder.parent / "fit-01").mkdir()
        (folder.parent / "fit-01/review.png").write_bytes(b"")
        with self.assertRaisesRegex(ValueError, "reference changed"):
            asset.publish(self.repo, asset.load_queue(self.repo)[1], ["crate"], "none.")


if __name__ == "__main__":
    unittest.main()
