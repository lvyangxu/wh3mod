"""Minimal Interception mouse driver client (ctypes, no wrapper dependency).

Run elevated: the Interception driver devices are only accessible to admins.

Usage:
  python interception_click.py test
  python interception_click.py click <screen_x> <screen_y>
  python interception_click.py relclick <dx> <dy>
  python interception_click.py move <screen_x> <screen_y>
"""
import ctypes
import sys
import time

DLL_PATH = r"E:\dev\wh3mod\tools\Interception\Interception\library\x64\interception.dll"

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


class POINT(ctypes.Structure):
    _fields_ = [("x", ctypes.c_long), ("y", ctypes.c_long)]


def load():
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
    return lib


def get_cursor():
    p = POINT()
    ctypes.windll.user32.GetCursorPos(ctypes.byref(p))
    return p.x, p.y


def screen_size():
    return (
        ctypes.windll.user32.GetSystemMetrics(0),
        ctypes.windll.user32.GetSystemMetrics(1),
    )


def main():
    try:
        # Per-monitor DPI aware, so GetSystemMetrics/GetCursorPos are physical 4K.
        ctypes.windll.shcore.SetProcessDpiAwareness(2)
    except Exception:
        pass
    lib = load()
    ctx = lib.interception_create_context()
    if not ctx:
        print("interception_create_context failed (run elevated / reboot done?)")
        return 1

    mouse = None
    # Interception device ids: keyboards 1..10, mice 11..20.
    for dev in range(1, 21):
        if lib.interception_is_mouse(dev):
            mouse = dev
            break
    if mouse is None:
        print("no Interception mouse device found")
        lib.interception_destroy_context(ctx)
        return 1

    print("mouse device =", mouse)
    print("screen =", screen_size())
    print("cursor before =", get_cursor())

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

    def move_rel(dx, dy):
        s = MouseStroke()
        s.state = 0
        s.flags = INTERCEPTION_MOUSE_MOVE_RELATIVE
        s.x = int(dx)
        s.y = int(dy)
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

    # clear a possibly stuck left button from the earlier malformed test
    release = MouseStroke()
    release.state = INTERCEPTION_MOUSE_LEFT_BUTTON_UP
    send(release)
    time.sleep(0.1)

    args = sys.argv[1:]
    if not args:
        args = ["test"]

    if args[0] == "test":
        print("send absolute -> 300,300:", move_abs(300, 300))
        time.sleep(0.3)
        print("cursor after abs =", get_cursor())
        print("send relative -> +100,+50:", move_rel(100, 50))
        time.sleep(0.3)
        print("cursor after rel =", get_cursor())
    elif args[0] == "move" and len(args) == 3:
        print("send absolute ->", args[1], args[2], ":", move_abs(int(args[1]), int(args[2])))
        time.sleep(0.2)
        print("cursor =", get_cursor())
    elif args[0] == "click" and len(args) == 3:
        print("send absolute ->", args[1], args[2], ":", move_abs(int(args[1]), int(args[2])))
        time.sleep(0.25)
        print("cursor =", get_cursor())
        print("click down/up =", click())
    elif args[0] == "relclick" and len(args) == 3:
        print("send relative ->", args[1], args[2], ":", move_rel(int(args[1]), int(args[2])))
        time.sleep(0.25)
        print("cursor =", get_cursor())
        print("click down/up =", click())
    else:
        print(__doc__)
        lib.interception_destroy_context(ctx)
        return 2

    lib.interception_destroy_context(ctx)
    return 0


if __name__ == "__main__":
    sys.exit(main())
