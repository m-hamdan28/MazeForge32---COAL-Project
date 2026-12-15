"""
Test driver for MazeForge32.exe (test tooling only - contains no program logic).

Runs the real Win32 executable under Wine inside a pseudo-terminal, sends key
presses, and reads the console screen back through a terminal emulator (pyte),
so tests can inspect what the user would see: cell colours, status bar, text.
"""
import os, re, sys, time
import pexpect, pyte

ROWS, COLS = 30, 120
EXE = os.path.join(os.path.dirname(__file__), "..", "build", "MazeForge32.exe")

# geometry copied from src/mazeforge.inc (checked by the tests)
CELLW, GRID_X, GRID_Y = 2, 1, 2
ROW_MSG, ROW_PROMPT = 23, 24
SIZES = {"Small": (9, 15), "Medium": (11, 21), "Large": (15, 25)}


class Maze:
    def __init__(self, cwd=None, size=(ROWS, COLS)):
        env = dict(os.environ, WINEDEBUG="-all", TERM="xterm")
        self.screen = pyte.Screen(size[1], size[0])
        self.stream = pyte.Stream(self.screen)
        self.p = pexpect.spawn("wine", [os.path.abspath(EXE)], env=env,
                               dimensions=size, encoding="utf-8", cwd=cwd,
                               timeout=5)
        self.raw = ""

    # ---- I/O ---------------------------------------------------------------
    def pump(self, seconds=0.3):
        """read whatever the program has printed for `seconds`"""
        end = time.time() + seconds
        while time.time() < end:
            try:
                data = self.p.read_nonblocking(65536, timeout=0.05)
                self.raw += data
                self.stream.feed(data)
            except pexpect.TIMEOUT:
                pass
            except pexpect.EOF:
                break

    def send(self, keys, wait=0.4):
        self.p.send(keys)
        self.pump(wait)

    def wait_for(self, text, timeout=40, row=None):
        """pump until `text` appears on the screen (optionally on one row)"""
        end = time.time() + timeout
        while time.time() < end:
            self.pump(0.2)
            hay = self.line(row) if row is not None else "\n".join(self.screen.display)
            if text in hay:
                return True
        return False

    def alive(self):
        return self.p.isalive()

    def close(self):
        try:
            self.p.terminate(force=True)
            self.p.close(force=True)
        except Exception:
            pass
        time.sleep(1.0)          # let Wine release the console before the next session

    # ---- screen inspection -------------------------------------------------
    def line(self, row):
        return self.screen.display[row].rstrip()

    def message(self):
        return self.line(ROW_MSG).strip()

    def text(self):
        return "\n".join(l.rstrip() for l in self.screen.display)

    def size(self):
        """(name, rows, cols) from the info line under the title"""
        m = re.search(r"Size: (\w+) \((\d+)x(\d+)\)", self.line(1))
        return (m.group(1), int(m.group(2)), int(m.group(3))) if m else None

    def seed(self):
        m = re.search(r"Seed: (\d+)", self.line(1))
        return int(m.group(1)) if m else None

    def maze(self):
        """the maze as a list of strings, read from the screen"""
        name, rows, cols = self.size()
        out = []
        for r in range(rows):
            out.append("".join(self.screen.buffer[GRID_Y + r][GRID_X + c * CELLW].data
                               for c in range(cols)))
        return out

    def cell_fg(self, r, c):
        return self.screen.buffer[GRID_Y + r][GRID_X + c * CELLW].fg

    def stat(self, label):
        """number from the right-hand statistics panel, e.g. stat('Visited Cells')"""
        for row in range(2, 17):
            t = self.screen.display[row][53:79]
            m = re.match(label + r":\s+(\d+)", t)
            if m:
                return int(m.group(1))
        return None

    def panel(self, row):
        return self.screen.display[row][53:79].rstrip()


def start(cwd=None):
    m = Maze(cwd=cwd)
    m.pump(2.5)
    return m


if __name__ == "__main__":
    m = start()
    print("\n".join(m.screen.display))
    m.close()
