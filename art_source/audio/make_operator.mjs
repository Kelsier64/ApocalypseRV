// Full-line performances, with the same local Kokoro installation as dispatch.
import { mkdirSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const home = process.env.USERPROFILE ?? process.env.HOME;
const dir = process.env.KOKORO_DIR ?? join(home, "Apps", "kokoro-tts");
const { KokoroTTS } = await import(pathToFileURL(join(dir, "node_modules/kokoro-js/dist/kokoro.js")).href);
const tts = await KokoroTTS.from_pretrained("onnx-community/Kokoro-82M-v1.0-ONNX", { dtype: "fp32", device: "cpu" });
const work = ".godot/operator";
mkdirSync(work, { recursive: true });
for (const [name, text] of Object.entries({
	reply: "Hello? Can you hear me? ... Please, say something.",
	lights: "I switched the lights off. ... They're still on.",
})) {
	const audio = await tts.generate(text, { voice: "af_heart", speed: 0.94 });
	audio.save(join(work, name + ".wav"));
}
