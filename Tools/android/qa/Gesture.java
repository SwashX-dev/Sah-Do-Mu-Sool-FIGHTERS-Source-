import android.os.SystemClock;
import android.view.InputDevice;
import android.view.InputEvent;
import android.view.MotionEvent;
import android.view.MotionEvent.PointerCoords;
import android.view.MotionEvent.PointerProperties;
import java.lang.reflect.Method;
import java.util.ArrayList;

/** ADB shell fixture for a disposable API 34 emulator. Never part of the game APK. */
public final class Gesture {
    private final ArrayList<PointerProperties> pointers = new ArrayList<>();
    private final ArrayList<PointerCoords> positions = new ArrayList<>();
    private final long start = SystemClock.uptimeMillis();
    private final Method dispatch;
    private final Object manager;

    private Gesture() throws Exception {
        Class<?> service = Class.forName("android.hardware.input.InputManagerGlobal");
        manager = service.getMethod("getInstance").invoke(null);
        dispatch = service.getMethod("injectInputEvent", InputEvent.class, int.class);
    }

    private void send(int action) throws Exception {
        MotionEvent event = MotionEvent.obtain(
            start, SystemClock.uptimeMillis(), action, pointers.size(),
            pointers.toArray(new PointerProperties[0]), positions.toArray(new PointerCoords[0]),
            0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0);
        try {
            if (!(boolean) dispatch.invoke(manager, event, 2)) {
                throw new IllegalStateException("Touch dispatch failed");
            }
        } finally {
            event.recycle();
        }
    }

    private void down(int x, int y) throws Exception {
        int index = pointers.size();
        PointerProperties props = new PointerProperties();
        props.id = index;
        props.toolType = MotionEvent.TOOL_TYPE_FINGER;
        pointers.add(props);
        PointerCoords point = new PointerCoords();
        point.x = x;
        point.y = y;
        point.pressure = 1f;
        point.size = .1f;
        positions.add(point);
        send(index == 0 ? MotionEvent.ACTION_DOWN :
             MotionEvent.ACTION_POINTER_DOWN | (index << MotionEvent.ACTION_POINTER_INDEX_SHIFT));
    }

    private void release() throws Exception {
        while (!pointers.isEmpty()) {
            int index = pointers.size() - 1;
            send(index == 0 ? MotionEvent.ACTION_UP :
                 MotionEvent.ACTION_POINTER_UP | (index << MotionEvent.ACTION_POINTER_INDEX_SHIFT));
            pointers.remove(index);
            positions.remove(index);
        }
    }

    private static void capture(String filename) throws Exception {
        SystemClock.sleep(700);
        Process shot = new ProcessBuilder("/system/bin/screencap", "-p", filename).start();
        if (shot.waitFor() != 0) throw new IllegalStateException("Failed to capture " + filename);
    }

    public static void main(String[] args) throws Exception {
        Gesture gesture = new Gesture();
        try {
            gesture.down(163, 551);
            gesture.positions.get(0).x = 265;
            gesture.send(MotionEvent.ACTION_MOVE);
            gesture.down(1360, 614);
            gesture.down(1229, 605);
            capture(args[0] + "/pressed.png");
            gesture.release();
            capture(args[0] + "/released.png");
        } finally {
            if (!gesture.pointers.isEmpty()) gesture.send(MotionEvent.ACTION_CANCEL);
        }
    }
}
