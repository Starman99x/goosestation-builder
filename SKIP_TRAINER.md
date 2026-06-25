# GooseStation Skip Trainer — Manual

The skip system automatically fast-forwards through **skippable sequences** — any stretch
where you have no meaningful control and nothing is lost by speeding through it: loading
screens, transition/area-change animations, fade-in/out sequences, intros that hide a load,
etc. (Resident Evil's room transitions are one example, not the only target.)

A **rule** tells the core how to recognize one game's skippable sequence by inspecting
emulated memory each frame. The **trainer** discovers that rule live, while you play, by
watching what's distinctive in RAM during the sequence vs. normal play. Rules are saved to a
human-editable YAML file and loaded automatically.

---

## Keymap (numpad — **NumLock ON**)

| Key | Action |
|----|----|
| **Numpad /** | Enable / disable the trainer (for the current game) |
| **Numpad 7** | Toggle the **"definitely IN-SEQ" mark** — hold ON while you're *certainly* in the skippable sequence (positive) |
| **Numpad 8** | Toggle the **"definitely OUT-SEQ" mark** — hold ON during *certain* normal gameplay (negative) |
| **Numpad \*** | Toggle the **live overlay** (mark state, counts, best marker) |
| **Numpad 0** | **Save** the best discovered rule to the YAML (active on next game load) |
| **Numpad .** | **Save all** surviving candidate rules (prune the rest in the YAML afterward) |
| **Numpad 4** | **Undo** the last mark (up to 8 levels back) |
| **Numpad 5** | **Reset** candidates — start over (persists; un-sticks a bad state) |

Numpad 7 and Numpad 8 are mutually exclusive — turning one on turns the other off.

> If a key doesn't register, toggle RetroArch **Game Focus** (default **Scroll Lock**) — it
> routes all keys to the core and disables RetroArch's own hotkeys.

## Controller (keyboard-less devices: Switch, Android)

Enable the **Skip Trainer Controller Hotkeys** core option, then **hold SELECT** on port 1 and
tap a button (the chord keeps these off during normal play):

| Button (hold SELECT) | Action |
|----------------------|--------|
| **R3** | Enable / disable the trainer |
| **Cross (✕)** | IN-SEQ mark |
| **Circle (○)** | OUT-SEQ mark |
| **L1** | Toggle the live overlay |
| **R2** | Save the best rule |
| **R1** | Save all surviving candidates |
| **L2** | Undo the last mark |
| **L3** | Reset candidates |

---

## Workflow

You teach the trainer with **two kinds of marks**: positive ("I'm *definitely* in the
sequence") and negative ("I'm *definitely* in normal gameplay"). Anything you leave unmarked
is **don't-care** — used for neither. This is what makes it accurate: you never have to
guess where the sequence exactly ends; just don't mark the fuzzy parts.

1. Load the game → **Numpad /** (enable) → **Numpad \*** (overlay on).
2. Enter a skippable sequence → **Numpad 7 ON** once you're *certainly* inside → **Numpad 7
   OFF** while you're *still certainly* inside (before control returns). Leave the start/end
   ramps **unmarked**.
3. During clear normal gameplay → **Numpad 8 ON** for a bit → **Numpad 8 OFF**. These are the
   negatives. Mark a few *different* gameplay moments.
4. Repeat across **several different** instances of the sequence (and varied gameplay).
5. Watch the overlay's candidate counts shrink toward a handful, then 1.
6. **Numpad 0** to save → **reload the game** → the sequence now skips. Popup: `skipN: skipped X frames`.

### Marking tips
- **Mark conservatively on both sides.** Only press Numpad 7 when you're *sure* it's the
  sequence, and Numpad 8 only when you're *sure* it's normal play. The fuzzy ramps/tails
  between them stay unmarked and can't poison anything — that's the point of the two-mark system.
- **A tight IN-SEQ mark at the very start of the sequence is often strongest** — it pins the
  freshly-created state (e.g. a just-allocated transition object). A quick double-tap right
  at the start frequently nails it.
- You need **both** kinds: positives alone won't narrow much, negatives alone can't confirm.
- **Variety beats volume:** a few *different* instances (and different gameplay spots)
  converge far better than many identical ones.
- Counts were good then **collapsed on one mark** → **Numpad 4** to undo it, then re-mark more
  carefully (you probably caught a ramp frame).

---

## The three lenses

The trainer runs **three detectors in parallel**, because games flag a skippable sequence in
different ways. The overlay shows a live candidate count for each (`ptr` / `bit` / `val`),
and **Numpad 0 saves whichever has converged best** (smallest non-zero count). You don't pick —
just watch which one narrows.

1. **Pointer lens (`ptr`)** — finds a fixed 32-bit slot that holds a **valid RAM pointer
   (a heap address) during the sequence and not during normal play**. Fits sequences driven
   by a *dynamically-allocated object* — e.g. an "event"/"transition" object created when the
   sequence begins and freed when it ends, referenced through a fixed pointer slot. The
   object moves each time; the *slot* doesn't. (Most games tested so far land here.)

2. **Bit lens (`bit`)** — finds a **single bit** that is constant **set** (or constant
   **clear**) during the sequence and the **opposite** during normal play. Fits sequences
   flagged by one bit inside a status/mode byte, where the rest of the byte is unrelated.

3. **Value lens (`val`)** — finds a **byte** that holds a **steady value during normal play
   and a different value throughout the sequence** ("byte ≠ its normal value"). Fits
   sequences flagged by a *mode/state enum*, including **multi-phase** ones: the value can
   change between phases yet stay distinct from the normal-play value the whole time, so it
   still spans the entire sequence.

If all three collapse to 0 even with careful, varied marking, that game's flag is something
none of these capture (e.g. a value that straddles its normal-play value, or no stable
per-frame signal at all) — that's the signal to extend the lenses, not a bug.

---

## Files

- **Rules:** `<RetroArch system dir>/goosestation/skip_rules.yaml` — human-editable. Ships
  with built-in defaults; your saves/edits merge on top **per rule** (matched by name), keyed
  by game serial. You can hand-edit `name`, `max_frames`, or the conditions, and share rules
  with others. New saves are auto-named `skip1`, `skip2`, … (rename them here if you like).
- **Trainer progress:** `<RetroArch save dir>/goose_skiptrainer_<serial>.cand` — per-game
  candidate state; resumes across sessions. Delete it, or press **Numpad 5**, to clear.

### Rule format
A serial maps to an optional `game_name` (readability only) and a `rules:` list — a game can
hold **several** rules (e.g. a room-transition skip and a separate load skip):
```yaml
SLUS-00747:
  game_name: "Resident Evil"                          # readability only
  rules:
    - name: "RE transition"                           # shown in the popup
      start: "N:0xXe488>=h80010000_0xXe488<h80200000" # rcheevos condition: sequence begins
      stop:  "O:0xXe488<h80010000_0xXe488>=h80200000" # rcheevos condition: sequence ends
      max_frames: 1200                                # safety cap (max frames to fast-forward)
```
Conditions use **rcheevos** syntax with **0-based RAM offsets** (so KSEG0 `0x8000e488`
becomes `0xe488`).

**Merge behavior:** your file layers on top of the built-in defaults per rule — a rule with a
new `name` is added; one whose `name` matches a built-in overrides just that rule. So you can
add a rule to a game without re-pasting its built-ins.

**Disable a built-in:** add an entry with its `name` and `disabled: true` (no start/stop
needed) — it's tombstoned without being deleted:
```yaml
SLUS-00747:
  rules:
    - name: "RE transition"
      disabled: true
```

**Multi-disc games:** add `serials: [SCUS-x, SCUS-y]` to apply one rule set to every disc.

---

## How the skip runs

When `start` becomes true, the core fast-forwards emulated frames (audio muted, frames not
presented) until `stop` becomes true or `max_frames` is hit, then resumes. Emulation still
runs every frame — loads genuinely complete faster, nothing is faked — so the result is
deterministic. There may be a brief audio gap during the fast-forward; that's expected.

## Notes
- The trainer only runs while **enabled (Numpad /)** — zero overhead otherwise.
- A saved rule takes effect on the **next game load**, not mid-session.
- Training uses extra RAM while enabled (the per-lens working buffers + undo snapshots);
  it's freed when you disable the trainer.
