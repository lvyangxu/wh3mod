"""Elevated Interception input daemon.

Watches E:\\dev\\wh3mod\\tools\\input_cmd.txt for one-line commands:
  click <screen_x> <screen_y>
  move  <screen_x> <screen_y>
  quit

All coordinates are physical 4K pixels (3840x2160).
"""
import ctypes
import os
import time

DLL_PATH = r"E:\dev\wh3mod\tools\Interception\Interception\library\x64\interception.dll"
CMD_PATH = r"E:\dev\wh3mod\tools\input_cmd.txt"
LOG_PATH = r"E:\dev\wh3mod\tools\input_daemon.log"

INTERCEPTION_MOUSE_MOVE_RELATIVE = 0x000
INTERCEPTION_MOUSE_MOVE_ABSOLUTE = 0x001
INTERCEPTION_MOUSE_LEFT_BUTTON_DOWN = 0x001
INTERCEPTION_MOUSE_LEFT_BUTTON_UP = 0x002


class MouseStroke(ctypes.Structure):
    _fields_ = [
        ("state", ctypes.c_ushort),
        ("flags", ctypes.c_ushort),
        ("rolling", ctypes.c_short),
        ("x", ctypes.c_int),
        ("y", ctypes.c_int),
        ("information", ctypes.c_uint),
    ]


def log(msg):
    line = time.strftime("%H:%M:%S ") + str(msg)
    print(line, flush=True)
    with open(LOG_PATH, "a", encoding="utf-8") as f:
        f.write(line + "\n")


def screen_size():
    return (
        ctypes.windll.user32.GetSystemMetrics(0),
        ctypes.windll.user32.GetSystemMetrics(1),
    )


def main():
    try:
        ctypes.windll.shcore.SetProcessDpiAwareness(2)
    except Exception:
        pass

    lib = ctypes.CDLL(DLL_PATH)
    lib.interception_create_context.restype = ctypes.c_void_p
    lib.interception_destroy_context.argtypes = [ctypes.c_void_p]
    lib.interception_is_mouse.argtypes = [ctypes.c_int]
    lib.interception_is_mouse.restype = ctypes.c_int
    lib.interception_send.argtypes = [
        ctypes.c_void_p,
        ctypes.c_int,
        ctypes.c_void_p,
        ctypes.c_uint,
    ]
    lib.interception_send.restype = ctypes.c_int

    ctx = lib.interception_create_context()
    if not ctx:
        log("create_context failed")
        return 1

    mouse = None
    for dev in range(11, 21):
        if lib.interception_is_mouse(dev):
            mouse = dev
            break
    if mouse is None:
        log("no mouse device")
        return 1

    log("daemon ready mouse=%s screen=%s" % (mouse, screen_size()))

    def send(stroke):
        return lib.interception_send(ctx, mouse, ctypes.byref(stroke), 1)

    def move_abs(x, y):
        sw, sh = screen_size()
        s = MouseStroke()
        s.state = 0
        s.flags = INTERCEPTION_MOUSE_MOVE_ABSOLUTE
        s.x = int(round(int(x) * 65535.0 / sw))
        s.y = int(round(int(y) * 65535.0 / sh))
        return send(s)

    def click():
        s = MouseStroke()
        s.flags = 0
        s.state = INTERCEPTION_MOUSE_LEFT_BUTTON_DOWN
        down = send(s)
        time.sleep(0.12)
        s.state = INTERCEPTION_MOUSE_LEFT_BUTTON_UP
        up = send(s)
        return down, up

    def button(state):
        s = MouseStroke()
        s.flags = 0
        s.state = state
        return send(s)

    # release any stuck button from earlier tests
    rel = MouseStroke()
    rel.state = INTERCEPTION_MOUSE_LEFT_BUTTON_UP
    send(rel)

    while True:
        if not os.path.exists(CMD_PATH):
            time.sleep(0.05)
            continue
        try:
            with open(CMD_PATH, "r", encoding="utf-8") as f:
                cmd = f.read().strip()
            os.remove(CMD_PATH)
        except Exception:
            time.sleep(0.05)
            continue

        try:
            parts = cmd.split()
            if not parts:
                continue
            if parts[0] == "click" and len(parts) == 3:
                x, y = int(parts[1]), int(parts[2])
                r = move_abs(x, y)
                time.sleep(0.25)
                d, u = click()
                log("click %d,%d move=%s down=%s up=%s" % (x, y, r, d, u))
            elif parts[0] == "move" and len(parts) == 3:
                x, y = int(parts[1]), int(parts[2])
                r = move_abs(x, y)
                log("move %d,%d -> %s" % (x, y, r))
            elif parts[0] == "down":
                log("down -> %s" % (button(INTERCEPTION_MOUSE_LEFT_BUTTON_DOWN),))
            elif parts[0] == "up":
                log("up -> %s" % (button(INTERCEPTION_MOUSE_LEFT_BUTTON_UP),))
            elif parts[0] == "drag" and len(parts) == 5:
                x1, y1, x2, y2 = (int(v) for v in parts[1:5])
                move_abs(x1, y1)
                time.sleep(0.2)
                down = button(INTERCEPTION_MOUSE_LEFT_BUTTON_DOWN)
                time.sleep(0.15)
                steps = 18
                for i in range(1, steps + 1):
                    move_abs(
                        x1 + (x2 - x1) * i / steps,
                        y1 + (y2 - y1) * i / steps,
                    )
                    time.sleep(0.03)
                time.sleep(0.2)
                up = button(INTERCEPTION_MOUSE_LEFT_BUTTON_UP)
                log(
                    "drag %d,%d -> %d,%d down=%s up=%s"
                    % (x1, y1, x2, y2, down, up)
                )
            elif parts[0] == "quit":
                log("quit")
                break
            else:
                log("unknown: " + cmd)
        except Exception as e:
            log("error: %r" % (e,))

    lib.interception_destroy_context(ctx)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
