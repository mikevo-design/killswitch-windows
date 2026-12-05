# Mascot animation frames

Generated with the built-in image_gen tool from `../logo.png`. The complete prompts are in `prompts.json`.

- `ready.png`: anticipation with narrowed eyes and an intact cable.
- `bite.png`: the jaw closes onto the cable.
- `snap.png`: the cable separates with a small pixel impact.
- `release.png`: the jaw opens and the cable reconnects.

The app pins the original upper head/ears/nose and draws only the generated eye and jaw regions to avoid frame registration drift. Assets are embedded in the EXE; no sidecar images are required at runtime.

An explicit On/Off action starts an 80 ms anticipation, then holds it while the operation runs. Successful completion plays 270 ms of result motion and returns to the original logo. Failure resets immediately. Background status polling and language changes never start animation. When Windows client-area animations are disabled, or the window is hidden, the mascot remains static. The timer stops during the waiting pose, after completion and when hidden.

`tests/MascotTests.cs` verifies the motion controller without touching services or firewall rules. `tests/MascotPreview.cs` renders the production control with all embedded assets. `tests/MascotGif.cs` packages those rendered frames as GIF previews.
