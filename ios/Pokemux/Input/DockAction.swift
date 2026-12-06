/// What the action button in the dock's right column does now: it sends what is written in an open Scratchpad, otherwise puts the keyboard
/// away while it is out, otherwise brings it up.
enum DockAction: Equatable {
    case send, hideKeyboard, showKeyboard

    static func current(hasInput: Bool, scratchpadOpen: Bool, keyboardActive: Bool) -> DockAction {
        if hasInput && scratchpadOpen { .send } else if keyboardActive { .hideKeyboard } else { .showKeyboard }
    }
}
