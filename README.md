### <img align="left" width="104" height="104" hspace="14" src="materials/speditor/icon128.png" alt="GM:FM"> GM:FM — Garry's Mod Filmmaker

Scenes, animation and film inside Garry's Mod — close to a full port of Source Filmmaker.
Called SPeditor until b0.1.

[![Steam Workshop](https://img.shields.io/endpoint.svg?url=https%3A%2F%2Fshieldsio-steam-workshop.jross.me%2F3817852435%2Fsubscriptions-text)](https://steamcommunity.com/sharedfiles/filedetails/?id=3817852435)

<br clear="left">

## About GM:FM

*The whole source code of GM:FM is open under the MIT license. Fork it, or dig into it if you
are an enthusiast. Changes from other developers may get into the Workshop version (always
credited) — message me on Steam first so I can look at what you have changed. The Simplified
Chinese translation is by [fugui9527121](https://github.com/fugui9527121) — thank you!*

This repository is the **full source code** of GM:FM — the addon, its gamemode, shaders and
tools. Release **r1.2.3** is the current version; **r1.2.2** is the previous one, and both are
described below. How to use the editor is explained inside the game: **Help → How to use**
(illustrated guides with live demonstrations).

## Changes and fixes (r1.2.3)

Release r1.2.3 collects the fixes made after r1.2.2.

**Attached objects and undo**

- A child attached to an object that is then deleted comes back attached at the same place on its
  parent when the deletion is undone with Ctrl+Z, even if the child was deleted too.

**Ghosts**

- Ghosts have an opacity setting: right-click the ghost button on the timeline for the slider
  (`gmfm_ghost_alpha`, 5–100%). The chosen opacity is kept between sessions.

**BVH**

- BVH on a ragdoll no longer turns the whole pose 90° to the side: the character faces where the
  take faces, and the head and eyes look forward. BVH import is still experimental.
- The BVH importer accepts RGB MoCap exports (generic/Blender SMPL-52 and 3ds Max Biped) and
  checks them strictly; on a foreign skeleton it keeps the existing manual bone map.

**Timeline and shots**

- The timeline toolbar wraps its buttons into a second row on narrow windows, so the shot, key
  and render buttons stay visible on smaller monitors and unusual aspect ratios.
- Split the shot at the playhead now cuts at the playhead instead of at the old first cut, and
  the first camera cut is anchored at frame 0 so shots, trimming and deleting match playback.

**Move gizmo**

- Move mode has the orange outer ring again: drag it to slide the object freely in the screen
  plane, as in SFM (the white centre ball still works the same way).

**Materials**

- Replacing a material in Object properties accepts a raw `.vtf` path (with or without the
  `materials/` prefix): it uses the material (`.vmt`) with the same name next to it, as SFM's
  Replacement Materials do. A texture without a `.vmt` there is refused with a message.

**Video**

- A rendered AVI is named `<name>.avi.dat` because the game does not let the editor write
  `.avi` directly. VLC plays it as it is; remove `.dat` from the name for other players.

## Changes and fixes (r1.2.2)

Release r1.2.2 collects the fixes and features made after r1.2.1.

**BVH and the ragdoll**

- BVH import is more stable: a character switched between a ragdoll and a model posed by bones
  stays on the floor, the new ragdoll receives the pose even before its bone names arrive on the
  client, and an imported BVH keeps the feet at the height the model was placed at. BVH import
  remains experimental.
- Physics off / on no longer lifts the character by the height of the pelvis and keeps the
  whole-model scale.

**Render**

- The AlphaShot cut-out can be filled with one colour or a palette of two to four colours,
  blended vertically, horizontally or diagonally; the preview shows the result.
- A picture can be saved as PNG, JPEG or a Steam screenshot. The Steam screenshot waits for the
  freshly written picture to load, so it is no longer tiled or noisy.
- A Defaults button in the Render window resets every picture and animation render setting; the
  camera, its effects and the scene are not changed.
- The background controls appear on the first choice of Colour or Palette, and palette swatches
  update when their values change.

**Interface**

- Notifications during a render are forced to the bottom-right corner; Interface settings →
  Notifications has a 2×2 grid for choosing any of the four corners.
- The model and effect pickers stay floating; viewports no longer rise above tool windows,
  double-click does not maximize dock windows, and the BVH windows resize like normal windows.

**Model browser**

- Spawn lists follow the Q menu hierarchy and icons: Half-Life 2, Team Fortress 2,
  Counter-Strike: Source, Builder, Garry's Mod, Comic Props and Construction Props with their
  subfolders. Mounted games use their real game icons, while the Games category keeps the
  joystick.

**Effects and faces**

- Effect properties have a direct Play in the animation link and note that .pcf particle systems
  cannot be resized in GMod.
- The face controls note the engine's 96 flex-controller limit; SFM's 128 flex controllers are
  not available in GMod.

## Changes and fixes (r1.2.1)

Release r1.2.1 fixes what was reported after r1.2.

**Attached objects keep their motion when detached**

- A key of an object held in a hand or at a bone takes the place the parent's last move gave it,
  not the place from the tick before: a weapon keyed right after the hand was posed no longer
  lags behind it.
- "Detach, keeping the motion" writes the sampled path as free keys even when older keys still say
  the object is attached: the object stays detached and follows the path the hand gave it.

**Materials do not leak backwards**

- A submaterial or a whole material keyed at a later frame no longer shows before its key on the
  first pass or in the first poster: a key clears the slots of its track that it does not set,
  while slots no key touches keep what another tool put there.
- A direct Material / SubMaterial tool change is taken by the next key and no longer keeps the
  next key from clearing its slots.

**BVH mocap moves the model**

- A ragdoll gets keys of its physics bodies from a BVH file, not bone offsets: the model no
  longer stays in its T-pose and its eyes keep their shape. The units and the up axis of the
  file are converted on import.
- A bone key of a hand or foot in the move mode holds its IK chain too: the first position key
  keeps its pose, and the limb plays as it does in the Graph editor.

**One picture render**

- The Picture tab of the Render window is the progressive render now (experimental): the passes refine the
  smoothing, the depth of field and the soft shadows, the same button stops the render, and Save
  writes the picture at any pass. Autosave, render elements and blur are in the same tab. The
  separate Poster window and its File menu item are gone; the render queue uses the same tab.
- Transparent background (PNG) now makes a real transparent picture: the AlphaShot method draws
  the map black in one picture and white in the other and turns the difference into the alpha
  channel, so the object keeps its edges with no background around it. It is a one-shot PNG;
  progressive passes, depth of field, render elements and the engine frame are not applied.
- The transparent background has edge cutoff, edge softness and clean edge colour, and the
  Render window preview shows the result over a checkerboard. It is still-picture only: an
  animation always has an opaque background. With the Steam screenshot format the transparent
  PNG is saved and the Steam screenshot is taken over black.
- The two viewports have separate Render look switches and, in each gear menu, a Buttons list that
  chooses which helper buttons that viewport shows.

**The built-in player shows the render look without smearing**

- The player's render-look frame is drawn into a texture of its own: while an animation plays it
  no longer floats or doubles. With the render look off nothing changes.

**Scene faces keep the expression that was set**

- A scene saves every face slider that differs from the model's own rest, including the middle
  of a two-sided TF2 slider (0). Before, those sliders were left out and the crooked
  bottom-of-range face came back after loading. Older scenes open with the rest face, and
  pending face edits are sent before the scene is written.

**Undo of Break into pieces restores the object**

- Undo after Break into pieces brings the original prop back visible, with its colour, material
  and look, not only its keys; redo hides it again and brings the pieces back.

**Scenes open on the frame they were saved at**

- A scene saves its playhead and restores it with the pose, attached objects included; older
  scenes open on frame 0. The influence of a look-at is saved too, so a camera no longer turns all
  the way to its target after loading.

## Changes and fixes (r1.2)

Release r1.2 is a hotfix for the problems reported after r1.1 and the Garry's Mod update.

**The engine frame renders again**

- After the update the game draws `PostRender` after VGUI, and the "engine frame" (`gmfm_render_engine 1`,
  for Workshop shaders) was taken there: the preview and the poster showed the editor windows
  inside the picture. The frame is now taken in `PostDrawEffects`, after the scene and the engine's
  effects and before the HUD and the interface; a frame that could not be taken is dropped instead
  of showing the windows.

**Faces keep the model's own rest**

- A spawn, a key and Reset face no longer put every flex slider at the middle. A TF2 mercenary's
  two-sided sliders rest at the bottom of their range, and the middle bent the face; faces work
  again, not only blink. The rest is remembered per model (`S.StoreFlexHome`), face keys leave the
  sliders they do not hold there, and the old "unset face" clean-up no longer drops them.

**Objects can be moved through everything**

- While an object is dragged (a gizmo, a key, playback) it no longer collides with the world,
  other props or the player: it passes through and gets its own collision group back a quarter of
  a second after the last move.

**Ghosts show the key's pose**

- A ghost now draws the bones of its key as well: a `prop_dynamic`'s pose and a ragdoll's fingers,
  not only where the object stood. The Bone keys and ghosts guide states when ghosts appear: the
  selected object, keys before and after the playhead, paused, in the Motion Editor.

### Run it from the source

1. Unsubscribe from GM:FM on the Workshop (two copies of the addon would clash).
2. Clone or unpack this repository into `garrysmod/addons/speditor` — the folder **must** be
   called `speditor` (the shader folder and the theme folder are looked for there).
3. Start Garry's Mod. Sandbox: C menu → GM:FM, or `gmfm_toggle`. The gamemode: Start New Game
   → gamemode **GM:FM**.

Lua autorefresh works for the files in `lua/`; a new file is picked up after
`lua/autorun/speditor_init.lua` is touched.

### What is where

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

### Build the Workshop package

`python3 tools/build_gma.py out.gma` — writes the GMA itself (the game's Linux `gmad` refuses
`shaders/fxc/*.vcs`), skipping what `addon.json` → `ignore` lists.

### Bug reports and ideas

Changes
that get into the Workshop version are credited by name. Bugs and ideas: the
[issues](https://github.com/DikiyChuvak/GMFM/issues) or the
[Workshop discussions](https://steamcommunity.com/workshop/filedetails/discussion/3817852435/567048683131023614/).

## License

GM:FM's own code and content: [MIT](LICENSE). The bundled skins, sounds and Source Filmmaker
pictures of other authors keep their own terms: [THIRD_PARTY.md](THIRD_PARTY.md).
