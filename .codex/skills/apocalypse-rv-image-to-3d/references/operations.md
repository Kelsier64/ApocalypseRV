# ComfyUI service and job operations

Use `$propPython`, `$propTools`, and `$propWork` from [the skill](../SKILL.md#generate).

## Start and diagnose the service

If preflight cannot reach `http://127.0.0.1:8000/health` during an asset-generation task, use the existing local launcher:

```powershell
& "$env:USERPROFILE/Apps/Pixal3D-API-v2/start.ps1"
```

Wait for the health response to report `backend.available=true`, then rerun preflight. If it stays unavailable, read `deployment/comfy.stderr.log` and `deployment/api-8000.stderr.log` beside the launcher. For a machine with only a known plain ComfyUI backend, pass `--backend http://127.0.0.1:8188` to preflight and generation. Reuse the installed service and weights.

## Resume and inspect

```powershell
$propJob = "$propWork/generation"
& $propPython "$propTools/generate.py" status --output $propJob
& $propPython "$propTools/generate.py" wait --output $propJob --timeout 900
& $propPython "$propTools/generate.py" collect --output $propJob
& $propPython "$propTools/generate.py" inspect --glb "$propJob/raw.glb"
```

- `status` checks once, `wait` polls and collects on completion, and `collect` checks and collects once. Reuse the saved job after an interrupted wait. An exit code of 3 means queued or running. `ART_REVIEW_REQUIRED` means ready for visual review.
- If submission stops because the shared queue is busy, wait until it is idle before starting another job. Leave other clients' jobs in the queue.
- For `SUBMISSION_INTENT` or `SUBMISSION_UNKNOWN`, keep the saved job and look up its `client_id` from `job.json` in the same backend's queue or history. Run `generate.py reconcile --output <job> --prompt-id <id>` on the matching prompt, then `wait`. If there is no confirmed match, report the uncertain outcome and keep the job for recovery. A second submission can duplicate the original.
