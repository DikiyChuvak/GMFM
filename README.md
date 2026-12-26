<div align="center">
  <img src="materials/speditor/icon128.png" width="112" height="112" alt="GM:FM icon">
  <h1>GM:FM — Garry's Mod Filmmaker</h1>
  <p><b>Scenes, animation and film inside Garry's Mod — close to a full port of Source Filmmaker.</b><br>
  <sub>Called SPeditor until b0.1.</sub></p>
  <p>
    <a href="https://steamcommunity.com/sharedfiles/filedetails/?id=3817852435"><img alt="Steam Workshop" src="https://img.shields.io/endpoint.svg?url=https%3A%2F%2Fshieldsio-steam-workshop.jross.me%2F3817852435%2Fsubscriptions-text"></a>
    <img alt="Version" src="https://img.shields.io/badge/version-r1.3-e08a2c">
    <img alt="License" src="https://img.shields.io/badge/license-MIT-3da639">
  </p>
</div>

<p align="center">
  <img src="docs/screenshots/editor.jpg" alt="GM:FM editor — Animation Set Editor, two viewports and the timeline" width="100%">
</p>

GM:FM turns Garry's Mod into a small film studio: **posters, scenes, animation and machinima**, close to a full port of **Source Filmmaker** — dockable windows, an Animation Set Editor, two viewports, a free work camera, a timeline, a rig and a graph editor — on any map.

The whole source code of GM:FM is open under the MIT license. Fork it, or dig into it if you are an enthusiast.

## Features

- **Animation Set Editor & Timeline** — objects, bones, faces and flexes; keyframes, element keys, bone keys, auto key, the tween machine, time selection tools, Clip / Motion / Graph editors, ghost poses and the Film strip with shots and camera cuts.
- **Scene & posing** — props, ragdolls and characters, gizmo in world or local space, IK, planted feet and hands, Auto pose, stretch, bone locks, constraints, attachment to objects and bones, pose library and pose layers.
- **Cameras, lights & effects** — scene cameras with lenses, depth of field, bloom, tone mapping, SSAO, camera effects, volumetric spot lights, light rigs, light masks, particles and FX clips.
- **Render** — still pictures and animation video, progressive rendering, AlphaShot transparent PNG, colour and palette backgrounds, render elements (depth, AO, edges), motion blur, engine-frame mode for Workshop shaders and the render queue.
- **Import & export** — scenes, poses, duplicator saves, Stop Motion Helper saves, BVH mocap motion (with bone maps for foreign skeletons), ready motions, reference video, glTF export and gameplay takes.
- **Garry's Mod Poser tools** — Face Poser, Eye Poser, Finger Poser and Inflator from the game's own tool gun, in the Animation Set Editor beside the SFM sliders.
- **Scene effects and tools** — spy invisibility (TF2 cloak shader), change of material, decals (including addons and mounted games), particles of other games, effect points, curves and arrays along them, and adding a saved scene to the current one.
- **Interface & guides** — English, Russian and Simplified Chinese interface, theme support, dockable layout, and in-game **Help → How to use** guides with live demonstrations.

## Screenshots

<p align="center">
  <img src="docs/screenshots/animation-set-editor.jpg" width="49%" alt="Animation Set Editor and viewports">
  <img src="docs/screenshots/render.jpg" width="49%" alt="Render window — Picture tab">
</p>
<p align="center"><sub>Animation Set Editor with two viewports · Render window (Picture)</sub></p>

<p align="center">
  <img src="docs/screenshots/animation-render.jpg" width="49%" alt="Render window — Animation tab">
  <img src="docs/screenshots/model-browser.jpg" width="49%" alt="Model Browser">
</p>
<p align="center"><sub>Render window (Animation) · Model Browser</sub></p>

<p align="center">
  <img src="docs/screenshots/lighting.jpg" width="49%" alt="Lighting and scene">
  <img src="docs/screenshots/effects-browser.jpg" width="49%" alt="Effect Browser">
</p>
<p align="center"><sub>Lights and scene view · Effect Browser</sub></p>

<p align="center">
  <img src="docs/screenshots/curve-editor.jpg" width="49%" alt="Curve editor">
  <img src="docs/screenshots/clip-editor.jpg" width="49%" alt="Clip editor timeline">
</p>
<p align="center"><sub>Curve editor · Clip editor timeline</sub></p>

<p align="center">
  <img src="docs/screenshots/interface-settings.jpg" height="330" alt="Interface settings">
  <img src="docs/screenshots/environment.jpg" height="330" alt="Environment window">
  <img src="docs/screenshots/object-properties.jpg" height="330" alt="Object properties">
  <img src="docs/screenshots/theme-menu.jpg" height="330" alt="Interface themes">
</p>
<p align="center"><sub>Interface settings · Environment · Object properties · Interface themes</sub></p>

## Posters made in GM:FM

<p align="center">
  <a href="docs/posters/poster.jpg"><img src="docs/posters/poster.jpg" width="100%" alt="Poster rendered in GM:FM"></a>
</p>
<p align="center">
  <img src="docs/posters/three-guys.jpg" width="49%" alt="Poster rendered in GM:FM">
  <img src="docs/posters/late-night.jpg" width="49%" alt="Poster rendered in GM:FM">
</p>

More windows, settings and step-by-step guides are inside the editor: **Help → How to use**.

## Get GM:FM

- **Steam Workshop:** [GM:FM](https://steamcommunity.com/sharedfiles/filedetails/?id=3817852435) — subscribe, then start a game with the **GM:FM** gamemode (main menu → Start New Game → gamemode list).
- **In Sandbox:** open it from the C menu → **GM:FM**, or Q menu → **GM:FM** tab → **Toggle editor**, or with the console command `gmfm_toggle` (for example `bind f6 gmfm_toggle`).
- On a server the editor is for admins by default: `gmfm_access admin | superadmin | all`.

### Run it from the source

1. Unsubscribe from GM:FM on the Workshop (two copies of the addon would clash).
2. Clone or unpack this repository into `garrysmod/addons/speditor` — the folder **must** be called `speditor` (the shader folder and the theme folder are looked for there).
3. Start Garry's Mod. Sandbox: C menu → GM:FM, or `gmfm_toggle`. The gamemode: Start New Game → gamemode **GM:FM**.

Lua autorefresh works for the files in `lua/`; a new file is picked up after `lua/autorun/speditor_init.lua` is touched.

## What's new in r1.3

Release r1.3 adds Garry's Mod's own posing tools, new scene effects and tools, and fixes the reports made after r1.2.3.

**Garry's Mod Poser tools in the Animation Set Editor**

- **Face Poser** — the tool's presets (`settings/presets/face`), quick faces, Flex Scale (-5..5), Randomize, quick filter and flex groups with their own Randomize / Clear.
- **Eye Poser** — 2D eye pad, Strabismus, eye size (`r_eyesize`), look at a clicked point / at you / reset aim.
- **Finger Poser** — works for the whole model too (Right / Left hand buttons), presets (`settings/presets/finger`), axis restriction, the GM:FM bend slider stays.
- **Inflator** — click or hold a body part in the viewport to make it fatter, Shift + click to make it thinner, reset all body parts.
- The panels are on by default; the gear menu of the Animation Set Editor or `gmfm_gmod_posers 0` brings the SFM sliders back. All edits undo, auto key and key as before.

**Scene effects and tools**

- **Effect points** — an effect with a length (tracer, beam) shows two draggable points in the viewport; move one and the other stays, the gizmo moves both; points can be put with a click. `lua/speditor/cl_fxpoints.lua`
- **Spy invisibility** — Team Fortress 2's cloak shader on any object: three styles, presets or any colour, with attached objects; Invisibility 0..1 is keyed or set by Vanish / Appear / Flicker buttons; Refraction sets the distortion. `lua/speditor/cl_cloak.lua`
- **Change of material** — an object goes from its own material to another from the feet up, from the head down, along the effect arrow or dissolving, with a glowing edge; material picker, path entry and eyedropper; Change 0..1 keyed. `lua/speditor/cl_matfx.lua`
- **Decals** — Create → Create decals… opens the Decals window (common decals, game sets, materials by folder, addons, mounted games), search and preview, click placement, attachment to bones on bodies, size, other variant and appear / vanish keys; up to 256 decals. The Effects window also lists particles of other mounted games. `lua/speditor/cl_decals.lua`
- **Curves and arrays** — Create → Curve: circle, line, arc, square, wave, spiral or drawn with clicks; Bezier points with handles, smooth, insert, delete, closed, visible on the render as a coloured line; array along the curve with copies, turning, keyed Shift and Same / Each apart modes. `lua/speditor/cl_curves.lua`
- **Add scene to current** — Scene page → Add to current: objects come where they were saved with attachments and animation; keys are recalculated at another frame rate and the timeline grows; camera cuts, FX clips, frame rate, work camera and environment stay the current scene's; one undo step. `lua/speditor/cl_scenemerge.lua`
- **Localization and documentation** — English, Russian and Simplified Chinese texts for the new tools, new in-game guides (GMod tools, effect points, spy invisibility, change of material, decals, curves, merging scenes, saving the map, safe render), About entries and this README.

**Fixes**

- **Map saves in singleplayer** — GM:FM scenes are saved inside Garry's Mod save games: after loading, objects, lights, cameras, effects and their animation (keys, sounds, cuts, tracks) come back in the Animation Set Editor; copies restored by the engine are replaced by the saved scene, so nothing is duplicated. `lua/speditor/sv_save.lua`, `sv_persistence.lua`
- **SFM theme error** — `derma_gwen.lua: attempt to index local 'tex' (a nil value)` when a theme texture is not loaded: the skin now checks the texture before making its nine-slice frame. `lua/speditor/skins/sfm.lua`
- **Safe render** — heavy maps / very large model meshes no longer crash the game with `CMatQueuedRenderContext:AllocVertices failed`: Safe render (`gmfm_render_safe_light`: 0 off, 1 auto, 2 always; in Render → Picture) skips light shadow maps, soft shadow passes, AO and multi-pass smoothing/DOF on a heavy scene; Render views no longer draw the HUD, view model, monitors or engine post-processing. `lua/speditor/cl_render.lua`, `cl_export.lua`, `cl_shadows.lua`, `cl_lights.lua`
- **Gameplay take sounds** — sounds inserted on the timeline are heard while recording gameplay, from the player's ears and following the take's animation frame; they are not recorded back into the take. `lua/speditor/saeditor/cl_saeditor_sound.lua`
- **Camera flight rebind** — Interface settings → Keys → Fly camera (hold), right mouse button by default or any key such as Alt; both viewports and the movement keys work with it. `lua/speditor/cl_keys.lua`, `cl_camera.lua`
- **Animation import for one-bone models** — a `prop_dynamic` model without physics with one bone (for example a vehicle rotor) now imports its sequence onto the root bone. `lua/speditor/saeditor/cl_saeditor.lua`, `cl_saeditor_ui.lua`, `sv_saeditor.lua`
- **Face on models without physics** — a `prop_dynamic` (such as an HWM playermodel) resets its flex weights every tick; the editor keeps the set slider values and paused face keys applied. `lua/speditor/sh_util.lua`, `sv_speditor.lua`, `saeditor/sv_saeditor.lua`
- **Pelvis drag** — dragging the root physics body of a ragdoll always carries the whole body, even with carrying children switched off. `lua/speditor/cl_gizmo.lua`

<details>
<summary><b>Previous releases — r1.2.3, r1.2.2, r1.2.1 and r1.2</b></summary>

### Changes and fixes (r1.2.3)

Release r1.2.3 collects the fixes made after r1.2.2.

- **Attached objects and undo** — a child attached to an object that is then deleted comes back attached at the same place on its parent when the deletion is undone with Ctrl+Z, even if the child was deleted too.
- **Ghosts** — ghost opacity slider on right-click of the timeline ghost button (`gmfm_ghost_alpha`, 5–100%), kept between sessions.
- **BVH** — ragdoll import no longer turns the pose 90° to the side: the character faces where the take faces, and the head and eyes look forward. The strict RGB MoCap importer supports generic/Blender SMPL-52 and 3ds Max Biped exports; foreign skeletons keep a per-model bone map.
- **Timeline and shots** — the timeline toolbar wraps its buttons into a second row on narrow windows; Split the shot at the playhead cuts at the playhead and the first camera cut is anchored at frame 0.
- **Move gizmo** — the orange outer ring is back: drag it to slide the object freely in the screen plane, as in SFM.
- **Materials** — replacing a material in Object properties accepts a raw `.vtf` path (with or without `materials/`): it uses the matching `.vmt` next to the texture, or shows a message if there is none.
- **Video** — a rendered AVI is named `<name>.avi.dat` because the game does not let the editor write `.avi` directly. VLC plays it as it is; remove `.dat` from the name for other players.

### Changes and fixes (r1.2.2)

Release r1.2.2 collects the fixes and features made after r1.2.1.

**BVH and the ragdoll**

- BVH import is more stable: a character switched between a ragdoll and a model posed by bones stays on the floor, the new ragdoll receives the pose even before its bone names arrive on the client, and an imported BVH keeps the feet at the height the model was placed at. BVH import remains experimental.
- Physics off / on no longer lifts the character by the height of the pelvis and keeps the whole-model scale.

**Render**

- The AlphaShot cut-out can be filled with one colour or a palette of two to four colours, blended vertically, horizontally or diagonally; the preview shows the result.
- A picture can be saved as PNG, JPEG or a Steam screenshot. The Steam screenshot waits for the freshly written picture to load, so it is no longer tiled or noisy.
- A Defaults button in the Render window resets every picture and animation render setting; the camera, its effects and the scene are not changed.
- The background controls appear on the first choice of Colour or Palette, and palette swatches update when their values change.

**Interface**

- Notifications during a render are forced to the bottom-right corner; Interface settings → Notifications has a 2×2 grid for choosing any of the four corners.
- The model and effect pickers stay floating; viewports no longer rise above tool windows, double-click does not maximize dock windows, and the BVH windows resize like normal windows.

**Model browser**

- Spawn lists follow the Q menu hierarchy and icons: Half-Life 2, Team Fortress 2, Counter-Strike: Source, Builder, Garry's Mod, Comic Props and Construction Props with their subfolders. Mounted games use their real game icons, while the Games category keeps the joystick.

**Effects and faces**

- Effect properties have a direct Play in the animation link and note that .pcf particle systems cannot be resized in GMod.
- The face controls note the engine's 96 flex-controller limit; SFM's 128 flex controllers are not available in GMod.

### Changes and fixes (r1.2.1)

Release r1.2.1 fixes what was reported after r1.2.

**Attached objects keep their motion when detached**

- A key of an object held in a hand or at a bone takes the place the parent's last move gave it, not the place from the tick before: a weapon keyed right after the hand was posed no longer lags behind it.
- "Detach, keeping the motion" writes the sampled path as free keys even when older keys still say the object is attached: the object stays detached and follows the path the hand gave it.

**Materials do not leak backwards**

- A submaterial or a whole material keyed at a later frame no longer shows before its key on the first pass or in the first poster: a key clears the slots of its track that it does not set, while slots no key touches keep what another tool put there.
- A direct Material / SubMaterial tool change is taken by the next key and no longer keeps the next key from clearing its slots.

**BVH mocap moves the model**

- A ragdoll gets keys of its physics bodies from a BVH file, not bone offsets: the model no longer stays in its T-pose and its eyes keep their shape. The units and the up axis of the file are converted on import.
- A bone key of a hand or foot in the move mode holds its IK chain too: the first position key keeps its pose, and the limb plays as it does in the Graph editor.

**One picture render**

- The Picture tab of the Render window is the progressive render now (experimental): the passes refine the smoothing, the depth of field and the soft shadows, the same button stops the render, and Save writes the picture at any pass. Autosave, render elements and blur are in the same tab. The separate Poster window and its File menu item are gone; the render queue uses the same tab.
- Transparent background (PNG) now makes a real transparent picture: the AlphaShot method draws the map black in one picture and white in the other and turns the difference into the alpha channel, so the object keeps its edges with no background around it. It is a one-shot PNG; progressive passes, depth of field, render elements and the engine frame are not applied.
- The transparent background has edge cutoff, edge softness and clean edge colour, and the Render window preview shows the result over a checkerboard. It is still-picture only: an animation always has an opaque background. With the Steam screenshot format the transparent PNG is saved and the Steam screenshot is taken over black.
- The two viewports have separate Render look switches and, in each gear menu, a Buttons list that chooses which helper buttons that viewport shows.

**The built-in player shows the render look without smearing**

- The player's render-look frame is drawn into a texture of its own: while an animation plays it no longer floats or doubles. With the render look off nothing changes.

**Scene faces keep the expression that was set**

- A scene saves every face slider that differs from the model's own rest, including the middle of a two-sided TF2 slider (0). Before, those sliders were left out and the crooked bottom-of-range face came back after loading. Older scenes open with the rest face, and pending face edits are sent before the scene is written.

**Undo of Break into pieces restores the object**

- Undo after Break into pieces brings the original prop back visible, with its colour, material and look, not only its keys; redo hides it again and brings the pieces back.

**Scenes open on the frame they were saved at**

- A scene saves its playhead and restores it with the pose, attached objects included; older scenes open on frame 0. The influence of a look-at is saved too, so a camera no longer turns all the way to its target after loading.

### Changes and fixes (r1.2)

Release r1.2 is a hotfix for the problems reported after r1.1 and the Garry's Mod update.

**The engine frame renders again**

- After the update the game draws `PostRender` after VGUI, and the "engine frame" (`gmfm_render_engine 1`, for Workshop shaders) was taken there: the preview and the poster showed the editor windows inside the picture. The frame is now taken in `PostDrawEffects`, after the scene and the engine's effects and before the HUD and the interface; a frame that could not be taken is dropped instead of showing the windows.

**Faces keep the model's own rest**

- A spawn, a key and Reset face no longer put every flex slider at the middle. A TF2 mercenary's two-sided sliders rest at the bottom of their range, and the middle bent the face; faces work again, not only blink. The rest is remembered per model (`S.StoreFlexHome`), face keys leave the sliders they do not hold there, and the old "unset face" clean-up no longer drops them.

**Objects can be moved through everything**

- While an object is dragged (a gizmo, a key, playback) it no longer collides with the world, other props or the player: it passes through and gets its own collision group back a quarter of a second after the last move.

**Ghosts show the key's pose**

- A ghost now draws the bones of its key as well: a `prop_dynamic`'s pose and a ragdoll's fingers, not only where the object stood. The Bone keys and ghosts guide states when ghosts appear: the selected object, keys before and after the playhead, paused, in the Motion Editor.

</details>

## What is where

| Path | What |
|---|---|
| `lua/autorun/speditor_init.lua` | loads everything: the lists `SHARED`, `SERVER_FILES`, `CLIENT_FILES` |
| `lua/speditor/sh_*.lua` | shared: settings (`sh_config`), languages (`sh_lang`), errors and reports, components |
| `lua/speditor/sv_*.lua` | server: objects, scenes, adopting map objects, PAC3, the Environment, the gamemode |
| `lua/speditor/cl_*.lua` | client: camera, gizmo, IK, rig, render (`cl_render`, `cl_export`, `cl_ssao`, `cl_postfx`), lights, effects, the whole interface (`cl_ui_*`), guides |
| `lua/speditor/saeditor/` | SAeditor — the animation component: tracks and keys, timeline, graph editor, sounds and lip sync, recorder, video |
| `lua/speditor/skins/` | Derma skins of the themes (GM:FM UI is `sfm.lua`) |
| `lua/entities/` | the editor's lights, cameras and effects |
| `gamemodes/gmfm/` | the GM:FM gamemode |
| `materials/`, `sound/`, `data_static/` | pictures, interface sounds, example scenes |
| `shaders_src/` → `shaders/fxc/` | HLSL sources of the SSAO, grain and colour correction shaders and their compiled `.vcs` (`shaders_src/build_vcs.py`; compile with `fxc /T ps_2_b`) |
| `tools/` | `build_gma.py` (the Workshop package), picture generators |
| `docs/` | screenshots and posters shown on this page |

### Build the Workshop package

`python3 tools/build_gma.py out.gma` — writes the GMA itself (the game's Linux `gmad` refuses `shaders/fxc/*.vcs`), skipping what `addon.json` → `ignore` lists.

### Bug reports and ideas

Bugs and ideas: the [issues](https://github.com/DikiyChuvak/GMFM/issues) or the [Workshop discussions](https://steamcommunity.com/workshop/filedetails/discussion/3817852435/567048683131023614/).

## License

GM:FM's own code and content: [MIT](LICENSE). The bundled skins, sounds and Source Filmmaker pictures of other authors keep their own terms: [THIRD_PARTY.md](THIRD_PARTY.md).
