class_name InputSetup
extends RefCounted
## Registers the prototype's input actions at runtime.
##
## Doing it here instead of in Project Settings means the game works the moment
## you press Play, with nothing to configure. It never overwrites actions you
## define yourself later -- it only fills in what is missing.

const ACTIONS := {
    "jump":       [KEY_SPACE, KEY_W, KEY_UP],
    "flip":       [KEY_E],
    "move_left":  [KEY_A, KEY_LEFT],
    "move_right": [KEY_D, KEY_RIGHT],
    "restart":    [KEY_R],
}

static func ensure() -> void:
    for action: String in ACTIONS:
        if not InputMap.has_action(action):
            InputMap.add_action(action)
        for key: int in ACTIONS[action]:
            var ev := InputEventKey.new()
            ev.physical_keycode = key
            if not InputMap.action_has_event(action, ev):
                InputMap.action_add_event(action, ev)
