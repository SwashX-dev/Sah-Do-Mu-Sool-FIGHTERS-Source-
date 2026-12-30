// The Home Screen app starts without a gesture. Resume Godot's own mixer
// on the same event stack as the player's tap, including after interruptions.
window.sdmsAudioReady = context => {
    const surface = document.getElementById('canvas');
    let activated = false;
    function resume() {
        if (document.hidden || context.state === 'closed' || context.state === 'running') return;
        context.resume().catch(() => {}); // Another real tap may be required.
    }
    function activate(event) {
        if (!event.isTrusted) return;
        activated = true;
        resume();
    }
    function restore() {
        if (activated) resume();
    }
    // Safari can allow audio only at touchend. Capture before the engine
    // consumes the event, without altering default handling or game input.
    for (const type of ['touchend', 'pointerup', 'click', 'keydown']) {
        surface.addEventListener(type, activate, {capture:true, passive:true});
    }
    document.addEventListener('visibilitychange', restore);
    window.addEventListener('pageshow', restore);
    window.addEventListener('focus', restore);
};
