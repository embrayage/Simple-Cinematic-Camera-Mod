# Optional gamepad shortcuts

Community contribution by [Wuawydu](https://github.com/Wuawydu), integrated with
the main UI's active-plan tracking. This addon is **not enabled automatically**.

Requires a main UI that provides `vi_cinematic.step` (0.3.1) and `vi_cinematic.hold`
(added after 0.3.1). The original v0.3.0 release archive provides neither.

## Install

Copy `vi_cinematic_pad.luau` into the runner's Vise `scripts` directory, beside
the generated `vi_cinematic.luau`. Vise hot-loads the addon. Remove only the addon
file to uninstall these shortcuts.

| Combination | Action |
| --- | --- |
| Hold **LB**, tap **D-pad Right** | Next exact plan, then hold it |
| Hold **LB**, tap **D-pad Left** | Previous exact plan, then hold it |
| Hold **LB**, tap **D-pad Down** | Hold the current shot (never releases, so a second tap is harmless) |
| Short tap of **R3** (optional, off by default) | Release the manual hold and let the game's own camera logic take over |

Buttons and the minimum 1.5-second cooldown are configurable at the top of the
file. To enable the release shortcut set `RELEASE_BUTTON = "R3"` (or another button);
only a short tap without the modifier counts, so holding R3 to look behind is ignored. Steps follow the actual active plan, including keyboard selections;
there is no duplicated list of plan IDs or independent gamepad counter.

This Luau-only helper does not consume controller input: buttons still reach
the game. R3 is avoided because it is a native cinematic-camera switch. D-pad
Up is deliberately unused because it exits cinematic mode. LB can also have a
game action; choose another modifier if needed for your setup.

Wait for the camera to settle before tapping again. The cooldown limits rapid
requests but is not an engine-completion acknowledgement. A newer request can
still replace one being prepared on a slow frame or during a scene transition.
