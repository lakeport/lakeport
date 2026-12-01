import sys, time, gi
gi.require_version('Atspi', '2.0')
from gi.repository import Atspi
appname = sys.argv[1]
want = set(x for a in sys.argv[2:] for x in a.split('|') if x)
deadline = time.time() + 40
found = set(); names = []
def walk(acc, depth=0):
    if acc is None or depth > 60: return
    try:
        n = acc.get_name() or ''; d = acc.get_description() or ''
        try: aid = acc.get_accessible_id() or ''
        except Exception: aid = ''
    except Exception: return
    for v in (n, d, aid):
        if v: names.append(v)
        if v in want: found.add(v)
    try: cnt = acc.get_child_count()
    except Exception: cnt = 0
    for i in range(cnt):
        try: walk(acc.get_child_at_index(i), depth + 1)
        except Exception: pass
while time.time() < deadline and found != want:
    names.clear(); found.clear()
    desk = Atspi.get_desktop(0)
    for i in range(desk.get_child_count()):
        app = desk.get_child_at_index(i)
        if app is not None: walk(app)
    if found == want: break
    time.sleep(1)
print("accessible names:", sorted(set(names))[:80])
print("matched:", sorted(found), "missing:", sorted(want - found))
sys.exit(0 if found == want else 1)
