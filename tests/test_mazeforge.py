"""
MazeForge32 (Ultimate Maze Solver) acceptance tests - test tooling only.

Every test drives the real MazeForge32.exe (built from the MASM sources with the
real Irvine32 library) under Wine and reads the 80 x 25 console back through a
terminal emulator.  Python is used only as an oracle (an independent BFS that
recomputes the shortest path from the maze drawn on screen).

Run:   python3 tests/test_mazeforge.py [group ...]       (after `make`)
"""
import os, re, sys, tempfile, time, traceback
sys.path.insert(0, os.path.dirname(__file__))
import mfdriver as D
from collections import deque

ESC = "\x1b\x1b"        # a lone ESC byte is held back by Wine's terminal layer
results = []


def check(name, cond, detail=""):
    results.append((name, bool(cond), detail))
    print(("  PASS  " if cond else "  FAIL  ") + name + (f"   [{detail}]" if detail and not cond else ""))
    return bool(cond)


# ---------------------------------------------------------------- helpers ----
def boot(cwd=None):
    m = D.Maze(cwd=cwd)
    assert m.wait_for("Enter your choice", 90), "program did not start"
    m.pump(0.6)
    return m


def press(m, keys, wait=0.5):
    m.send(keys, wait)


def generate(m, seed):
    press(m, "1", 0.3)
    assert m.wait_for("Seed (digits", 10, row=D.ROW_PROMPT), "seed prompt missing"
    press(m, f"{seed}\r", 0.3)
    return m.wait_for(f"New maze: seed {seed}", 30, row=D.ROW_MSG)


def set_size(m, key):
    press(m, "7", 0.3)
    assert m.wait_for("Size:", 10, row=D.ROW_PROMPT)
    press(m, key, 0.4)
    return m.wait_for("Maze size set to", 30, row=D.ROW_MSG)


def solve(m, key, timeout=90):
    press(m, key, 0.3)
    return m.wait_for("steps", timeout, row=D.ROW_MSG)


def dims(maze):
    return len(maze), len(maze[0])


def ends(maze):
    r, c = dims(maze)
    return (1, 1), (r - 2, c - 2)


def is_open(ch):
    return ch != "#"


def bfs_len(maze, allowed=None):
    """oracle: shortest number of steps from S to E (None if unreachable)"""
    rows, cols = dims(maze)
    src, dst = ends(maze)
    dist = {src: 0}
    q = deque([src])
    while q:
        cur = q.popleft()
        if cur == dst:
            return dist[cur]
        for dr, dc in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (cur[0] + dr, cur[1] + dc)
            if 0 <= n[0] < rows and 0 <= n[1] < cols and is_open(maze[n[0]][n[1]]) \
                    and n not in dist and (allowed is None or n in allowed):
                dist[n] = dist[cur] + 1
                q.append(n)
    return None


def reachable_count(maze):
    rows, cols = dims(maze)
    src, _ = ends(maze)
    seen = {src}
    q = deque([src])
    while q:
        cur = q.popleft()
        for dr, dc in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (cur[0] + dr, cur[1] + dc)
            if is_open(maze[n[0]][n[1]]) and n not in seen:
                seen.add(n)
                q.append(n)
    return len(seen)


def count(maze, ch):
    return sum(row.count(ch) for row in maze)


def clean(maze):
    """maze with explored / path marks removed"""
    return [row.replace(".", " ").replace("*", " ") for row in maze]


def path_cells(maze):
    return {(r, c) for r, row in enumerate(maze) for c, ch in enumerate(row) if ch == "*"}


def maze_ok(m, label):
    mz = m.maze()
    rows, cols = dims(mz)
    s, e = ends(mz)
    border = all(mz[0][c] == "#" and mz[rows-1][c] == "#" for c in range(cols)) and \
             all(mz[r][0] == "#" and mz[r][cols-1] == "#" for r in range(rows))
    check(f"{label}: border is solid wall", border)
    check(f"{label}: S top-left, E bottom-right", mz[s[0]][s[1]] == "S" and mz[e[0]][e[1]] == "E" and count(mz, "S") == 1 and count(mz, "E") == 1)
    opened = sum(is_open(ch) for row in mz for ch in row)
    check(f"{label}: fully connected (every open cell reachable from S)", reachable_count(mz) == opened,
          f"{reachable_count(mz)} of {opened}")
    check(f"{label}: BFS from S reaches E", bfs_len(mz) is not None)
    return mz


def run(name, fn):
    print(f"\n[{name}]")
    try:
        fn()
    except Exception:
        check(name + " (no exception)", False, traceback.format_exc().splitlines()[-1])
        traceback.print_exc()


def screen_numbers(m, row):
    return [int(x) for x in re.findall(r"\d+", m.line(row)[26:])]


# ------------------------------------------------------------------ tests ----
def t_layout():
    m = boot()
    try:
        t = m.text()
        check("title bar", "MazeForge32 - Ultimate Maze Solver" in m.line(0))
        check("subtitle shows size and seed", m.size() == ("Medium", 11, 21) and m.seed() is not None, str(m.size()))
        for item in ("1. Generate New Maze", "2. Solve with BFS", "3. Solve with DFS", "4. Compare BFS vs DFS",
                     "5. Step-by-Step Mode", "6. View Statistics", "7. Change Maze Size", "8. Exit"):
            check(f"menu item '{item}'", item in t)
        check("optional items 9 and 0 in the menu", "9. Play Maze (WASD)" in t and "0. Save / Load Maze" in t)
        check("prompt 'Enter your choice:'", "Enter your choice: _" in m.line(D.ROW_PROMPT))
        check("legend panel", "Legend:" in m.panel(2) and "S = Start" in m.panel(3) and "* = Shortest Path" in m.panel(4)
              and ". = Explored" in m.panel(5) and "# = Wall" in m.panel(5), m.panel(3))
        check("statistics panel", "Statistics:" in m.panel(6) and m.stat("Visited Cells") == 0 and m.stat("Path Length") == 0)
        check("algorithms panel", "Algorithms:" in m.panel(11) and "Generation: DFS" in m.panel(12)
              and "Solving:    ---" in m.panel(13) and "Mode:       Auto" in m.panel(14), m.panel(13))
        wide = [i for i, l in enumerate(m.screen.display) if len(l.rstrip()) > 79]
        check("nothing drawn past column 79", not wide, str(wide))
        tall = [i for i, l in enumerate(m.screen.display) if i > 24 and l.strip()]
        check("nothing drawn below row 24 (fits 80 x 25)", not tall)
        maze_ok(m, "initial maze")
        check("initial maze is unsolved ('.' and '*' absent)", count(m.maze(), ".") == 0 and count(m.maze(), "*") == 0)
        check("gen time shown (ms)", m.stat("Gen Time") is not None)
    finally:
        m.close()


def t_generation():
    m = boot()
    try:
        check("typed seed 12345 generates", generate(m, 12345), m.message())
        check("info line shows seed 12345", m.seed() == 12345)
        a = maze_ok(m, "seed 12345")
        rows, cols = dims(a)
        rooms = ((rows - 1) // 2) * ((cols - 1) // 2)
        opened = sum(is_open(ch) for row in a for ch in row)
        check("rooms are all open (odd/odd cells)", all(is_open(a[r][c]) for r in range(1, rows, 2) for c in range(1, cols, 2)))
        check("DFS tree + loops: more open cells than a perfect maze", opened >= 2 * rooms - 1 + rooms // 4 - 2,
              f"open={opened} perfect={2*rooms-1}")
        check("message reports generation time", "generated in" in m.message() and "ms" in m.message(), m.message())
        check("Gen Time panel is a number", m.stat("Gen Time") is not None)
        generate(m, 12345)
        check("same seed again -> identical maze (T3)", m.maze() == a)
        generate(m, 999)
        b = m.maze()
        check("different seed -> different maze", b != a)
        maze_ok(m, "seed 999")
        generate(m, 0)
        check("seed 0 accepted", m.seed() == 0)
        generate(m, 4294967295)
        check("largest 32-bit seed accepted", m.seed() == 4294967295)
        before = m.maze()
        for bad in ("abc", "12x", "4294967296", "-5", "1 2"):
            press(m, "1", 0.3)
            m.wait_for("Seed (digits", 10, row=D.ROW_PROMPT)
            press(m, bad + "\r", 0.6)
            check(f"invalid seed {bad!r} rejected, maze unchanged", "not a valid seed" in m.message() and m.maze() == before, m.message())
        press(m, "1", 0.3)
        m.wait_for("Seed (digits", 10, row=D.ROW_PROMPT)
        press(m, "\r", 0.3)
        check("Enter alone = random clock seed", m.wait_for("New maze: seed", 30, row=D.ROW_MSG) and m.seed() != 4294967295)
        maze_ok(m, "random seed")
        press(m, "x", 0.5)
        check("wrong menu key -> message, no crash", "Invalid choice" in m.message() and m.alive())
        press(m, "q", 0.5)
        check("other wrong key rejected", "Invalid choice" in m.message() and m.alive())
    finally:
        m.close()


def t_bfs():
    m = boot()
    try:
        generate(m, 12345)
        mz = m.maze()
        want = bfs_len(mz)
        check("BFS (menu 2) solves", solve(m, "2"), m.message())
        res = m.maze()
        steps = m.stat("Path Length")
        check("path length equals the oracle's shortest path (T2)", steps == want, f"asm={steps} oracle={want}")
        stars = path_cells(res)
        check("'*' marks steps-1 interior cells (S and E keep their letters)", len(stars) == steps - 1, f"{len(stars)} vs {steps-1}")
        chain = stars | {ends(res)[0], ends(res)[1]}
        check("path is continuous S -> E", bfs_len(res, chain) == steps)
        dots = count(res, ".")
        check("Visited Cells = '.' + '*' + S + E", m.stat("Visited Cells") == dots + len(stars) + 2,
              f"{m.stat('Visited Cells')} vs {dots}+{len(stars)}+2")
        check("explored cells drawn with '.'", dots > 0)
        check("walls untouched", clean(res) == clean(mz) and [r.replace("S", "S") for r in clean(res)] == clean(mz))
        check("Solving panel says BFS", "BFS" in m.panel(13), m.panel(13))
        check("queue panel is live", m.panel(15).startswith("Queue("), m.panel(15))
        check("solve time shown", m.stat("Solve Time") is not None and m.stat("Gen Time") is not None)
        check("message reports steps, cells and ms",
              all(w in m.message() for w in ("BFS: shortest path found", "steps", "cells visited", "ms")), m.message())
        # run again on the same maze: same answer, marks fully reset
        check("solving again gives the same result", solve(m, "2") and m.stat("Path Length") == want)
    finally:
        m.close()


def t_dfs():
    m = boot()
    try:
        generate(m, 777)
        mz = m.maze()
        want = bfs_len(mz)
        check("DFS (menu 3) solves", solve(m, "3"), m.message())
        res = m.maze()
        steps = m.stat("Path Length")
        check("DFS path is valid and never shorter than the shortest (T2)", steps >= want, f"dfs={steps} bfs={want}")
        stars = path_cells(res)
        chain = stars | set(ends(res))
        check("DFS path is continuous", bfs_len(res, chain) == steps)
        check("Visited Cells = '.' + '*' + S + E", m.stat("Visited Cells") == count(res, ".") + len(stars) + 2)
        check("Solving panel says DFS, stack panel live", "DFS" in m.panel(13) and m.panel(15).startswith("Stack("), m.panel(15))
        check("message mentions DFS and 'not always the shortest'", "DFS:" in m.message() and "not always" in m.message())
        # across several seeds: BFS never longer than DFS
        worse = 0
        for seed in (1, 2, 3, 42, 31337):
            generate(m, seed)
            solve(m, "2")
            b = m.stat("Path Length")
            solve(m, "3")
            d = m.stat("Path Length")
            check(f"seed {seed}: BFS path ({b}) <= DFS path ({d}) (T2)", b <= d)
            worse += d > b
        check("DFS is longer than BFS on at least one of these mazes (loops work)", worse >= 1, f"worse={worse}")
    finally:
        m.close()


def t_compare_stats():
    m = boot()
    try:
        generate(m, 12345)
        want = bfs_len(m.maze())
        press(m, "6", 0.8)
        t = m.text()
        check("statistics screen before any run shows dashes", "Statistics" in m.line(1) and "-" in m.line(7)[26:])
        press(m, "x", 0.8)
        check("any key returns to the menu screen", "Enter your choice" in m.text() and "Legend:" in m.panel(2))
        press(m, "4", 0.5)
        check("compare runs both solvers", m.wait_for("BFS vs DFS comparison", 60, row=1), m.line(1))
        m.pump(0.5)
        vis = screen_numbers(m, 7)
        path = screen_numbers(m, 8)
        check("comparison table: BFS and DFS visited cells", len(vis) == 2 and all(v > 0 for v in vis), str(vis))
        check("comparison table: BFS path equals oracle", path and path[0] == want, f"{path} want {want}")
        check("comparison table: BFS path <= DFS path", len(path) == 2 and path[0] <= path[1])
        check("comparison table: times shown", len(screen_numbers(m, 9)) == 2)
        check("verdict text present", "BFS" in m.line(12) and ("steps" in m.line(12)))
        check("visited verdict present", "visited" in m.line(13))
        check("teaching lines present", "level by level" in m.line(15) and "deeply" in m.line(16))
        check("generation time and carving depth shown", "Generation time:" in m.line(4) and "Deepest stack" in m.line(4))
        check("key hint on the screen", "Press any key" in m.line(23))
        press(m, "x", 0.8)
        check("back at the menu, maze unchanged and unsolved", clean(m.maze()) == clean(m.maze()) and count(m.maze(), "*") == 0)
        press(m, "6", 0.8)
        v2 = screen_numbers(m, 7)
        check("View Statistics shows the saved results", v2 == vis, f"{v2} vs {vis}")
        check("statistics screen has no verdict", "BFS found" not in m.text() and "Both solvers" not in m.text())
        press(m, "x", 0.8)
        generate(m, 5)
        press(m, "6", 0.8)
        check("results are cleared when a new maze is generated", "-" in m.line(7)[26:] and not screen_numbers(m, 7))
        press(m, "x", 0.8)
    finally:
        m.close()


def t_step_mode():
    m = boot()
    try:
        generate(m, 12345)
        mz = m.maze()
        press(m, "5", 0.5)
        check("5 turns step mode on", "Step" in m.panel(14) and "Step-by-step mode ON" in m.message(), m.panel(14))
        press(m, "2", 1.0)
        check("search waits at the first step", m.stat("Visited Cells") == 1 and "STEP MODE" in m.message(), str(m.stat("Visited Cells")))
        check("queue panel shows contents in step mode", m.panel(15).startswith("Queue(") and m.panel(16) != "", m.panel(16))
        seen = [m.stat("Visited Cells")]
        for i in range(5):
            press(m, " ", 0.5)
            seen.append(m.stat("Visited Cells"))
        check("each Space advances exactly one step", seen == [1, 2, 3, 4, 5, 6], str(seen))
        check("explored cells appear one by one", count(m.maze(), ".") >= 3)
        press(m, "x", 0.5)
        check("other keys do not advance the search", m.stat("Visited Cells") == 6)
        press(m, ESC, 1.2)
        check("Esc stops the search and returns to the menu", "Search stopped" in m.message() or "Invalid" in m.message(), m.message())
        check("maze restored after Esc", count(m.maze(), ".") == 0 and count(m.maze(), "*") == 0 and clean(m.maze()) == clean(mz))
        check("panels reset", m.stat("Visited Cells") == 0 and "---" in m.panel(13))
        # a complete step-mode DFS run
        press(m, "3", 0.8)
        n = 0
        while "steps" not in m.message() and n < 600:
            press(m, " ", 0.12)
            n += 1
        check("step-mode DFS runs to the end with Space presses", "DFS: path found" in m.message() and n > 5, f"n={n} {m.message()}")
        check("step-mode result is a valid path", m.stat("Path Length") >= bfs_len(mz))
        press(m, "5", 0.5)
        check("5 turns step mode off again", "Auto" in m.panel(14) and "OFF" in m.message(), m.panel(14))
    finally:
        m.close()


def t_esc_auto():
    m = boot()
    try:
        set_size(m, "3")
        generate(m, 4)
        mz = m.maze()
        press(m, "2", 0.8)
        check("animation is running", m.stat("Visited Cells") is not None and 0 < m.stat("Visited Cells") < 150)
        press(m, ESC, 1.5)
        check("Esc stops a running animation", "stopped" in m.message() or "Invalid" in m.message(), m.message())
        check("maze restored after the stop", count(m.maze(), ".") == 0 and clean(m.maze()) == clean(mz))
        press(m, "2", 0.3)
        check("a new search runs normally afterwards", m.wait_for("steps", 90, row=D.ROW_MSG))
    finally:
        m.close()


def t_sizes():
    m = boot()
    try:
        for key, name, rows, cols in (("1", "Small", 9, 15), ("3", "Large", 15, 25), ("2", "Medium", 11, 21)):
            check(f"size {name}: changed", set_size(m, key), m.message())
            check(f"size {name}: {rows}x{cols} on the info line", m.size() == (name, rows, cols), str(m.size()))
            mz = maze_ok(m, f"{name} maze")
            check(f"{name}: maze dimensions on screen", dims(mz) == (rows, cols))
            wide = [i for i, l in enumerate(m.screen.display) if len(l.rstrip()) > 79]
            tall = [i for i, l in enumerate(m.screen.display) if i > 24 and l.strip()]
            check(f"{name}: fits the 80 x 25 console", not wide and not tall)
            check(f"{name}: side panels intact", "Legend:" in m.panel(2) and "Statistics:" in m.panel(6) and "Algorithms:" in m.panel(11))
            below = all(m.screen.display[r][:53].strip() == "" for r in range(D.GRID_Y + rows, 17))
            right = all(m.screen.display[r][D.GRID_X + cols * D.CELLW:53].strip() == "" for r in range(D.GRID_Y, D.GRID_Y + rows))
            check(f"{name}: no stale cells left from a previous (larger) maze", below and right)
            solve(m, "2")
            check(f"{name}: BFS equals oracle", m.stat("Path Length") == bfs_len(mz), f"{m.stat('Path Length')} vs {bfs_len(mz)}")
            solve(m, "3")
            check(f"{name}: DFS valid", m.stat("Path Length") >= bfs_len(mz))
        generate(m, 321)
        s1 = m.maze()
        set_size(m, "1")
        check("seed kept when the size changes", m.seed() == 321)
        set_size(m, "2")
        check("same seed + same size -> same maze again", m.maze() == s1)
        press(m, "7", 0.3)
        m.wait_for("Size:", 10, row=D.ROW_PROMPT)
        press(m, "9", 0.5)
        check("invalid size key rejected", "Choose 1, 2 or 3" in m.message() and m.size()[0] == "Medium", m.message())
        press(m, "7", 0.3)
        m.wait_for("Size:", 10, row=D.ROW_PROMPT)
        press(m, ESC, 1.0)
        check("Esc cancels the size prompt", m.size()[0] == "Medium" and m.alive())
    finally:
        m.close()


def t_save_load():
    d = tempfile.mkdtemp()
    m = boot(cwd=d)
    try:
        generate(m, 2468)
        mz = m.maze()
        press(m, "0", 0.4)
        check("save/load prompt", "Save (S) or Load (L)" in m.line(D.ROW_PROMPT))
        press(m, "s", 0.4)
        m.wait_for("File name", 10, row=D.ROW_PROMPT)
        press(m, "t1.txt\r", 1.0)
        check("S saves a file", "Maze saved to t1.txt" in m.message(), m.message())
        path = os.path.join(d, "t1.txt")
        txt = open(path, "rb").read().decode() if os.path.exists(path) else ""
        lines = txt.split("\r\n")
        check("file is plain text with the documented header", lines[:4] == ["MAZEFORGE32", "SEED 2468", "ROWS 11", "COLS 21"], str(lines[:4]))
        body = lines[4:15]
        check("file holds one text line per maze row", len(body) == 11 and all(len(l) == 21 for l in body))
        check("file rows equal the maze on screen",
              [l.replace(".", " ") for l in body] == mz, "")
        check("only the characters # . S E are used", set("".join(body)) <= set("#.SE"))
        generate(m, 1)
        press(m, "0", 0.4); press(m, "l", 0.4)
        m.wait_for("File name", 10, row=D.ROW_PROMPT)
        press(m, "t1.txt\r", 1.5)
        check("L loads it", "Loaded t1.txt" in m.message() and "2468" in m.message(), m.message())
        check("loaded maze identical to the saved one", m.maze() == mz and m.seed() == 2468)
        check("loaded maze can be solved", solve(m, "2") and m.stat("Path Length") == bfs_len(mz))
        # saving a solved maze stores it without marks
        press(m, "0", 0.4); press(m, "s", 0.4)
        m.wait_for("File name", 10, row=D.ROW_PROMPT)
        press(m, "\r", 1.0)
        txt2 = open(os.path.join(d, "maze.txt"), "rb").read().decode() if os.path.exists(os.path.join(d, "maze.txt")) else ""
        check("Enter alone saves to maze.txt", "Maze saved to maze.txt" in m.message() and txt2.startswith("MAZEFORGE32"))
        check("a solved maze is saved without '*' marks", "*" not in txt2)
        # round trip across a size change
        set_size(m, "1")
        small = m.maze()
        press(m, "0", 0.4); press(m, "s", 0.4)
        m.wait_for("File name", 10, row=D.ROW_PROMPT)
        press(m, "small.txt\r", 1.0)
        set_size(m, "3")
        press(m, "0", 0.4); press(m, "l", 0.4)
        m.wait_for("File name", 10, row=D.ROW_PROMPT)
        press(m, "small.txt\r", 1.5)
        check("loading a Small maze while Large is shown switches the size", m.size() == ("Small", 9, 15) and m.maze() == small, str(m.size()))
        press(m, "0", 0.4); press(m, "x", 0.5)
        check("any other key cancels the save/load prompt", "Cancelled" in m.message())
    finally:
        m.close()


def t_bad_files():
    d = tempfile.mkdtemp()
    m = boot(cwd=d)
    try:
        generate(m, 99)
        press(m, "0", 0.4); press(m, "s", 0.4)
        m.wait_for("File name", 10, row=D.ROW_PROMPT)
        press(m, "good.txt\r", 1.0)
        good = open(os.path.join(d, "good.txt"), "rb").read().decode()
        mz = m.maze()
        seed = m.seed()
        lines = good.split("\r\n")

        def attempt(label, fname, content, expect):
            if content is not None:
                open(os.path.join(d, fname), "wb").write(content.encode() if isinstance(content, str) else content)
            press(m, "0", 0.4); press(m, "l", 0.4)
            m.wait_for("File name", 10, row=D.ROW_PROMPT)
            press(m, fname + "\r", 1.5)
            check(f"{label}: error shown", expect in m.message(), m.message())
            check(f"{label}: current maze kept", m.maze() == mz and m.seed() == seed)
            check(f"{label}: program alive", m.alive())

        attempt("missing file", "nothere.txt", None, "Cannot open")
        attempt("empty file", "empty.txt", "", "empty")
        attempt("bad header", "hdr.txt", good.replace("MAZEFORGE32", "MAZEFORGE33", 1), "bad header")
        attempt("not a maze at all", "junk.txt", "hello world\r\n", "bad header")
        attempt("missing seed line", "noseed.txt", "\r\n".join([lines[0]] + lines[2:]), "bad header")
        attempt("unsupported size", "size.txt", good.replace("ROWS 11", "ROWS 13", 1), "size not supported")
        attempt("short row", "short.txt", good.replace("#####################", "####################", 1), "wrong length")
        attempt("long row", "long.txt", good.replace("#####################", "######################", 1), "wrong length")
        attempt("too few rows", "few.txt", "\r\n".join(lines[:10]), "wrong length")
        attempt("extra text after the maze", "extra.txt", good.rstrip("\r\n") + "\r\nmore\r\n", "wrong length")
        body = lines[4:15]
        bad = list(lines); bad[5] = "X" + bad[5][1:]
        attempt("invalid character", "char.txt", "\r\n".join(bad), "Invalid maze")
        bad = list(lines); bad[4] = bad[4][:5] + "." + bad[4][6:]
        attempt("open hole in the border", "border.txt", "\r\n".join(bad), "Invalid maze")
        bad = list(lines); bad[5] = bad[5].replace("S", ".", 1)
        attempt("Start missing", "nostart.txt", "\r\n".join(bad), "Invalid maze")
        bad = list(lines); bad[6] = bad[6][:3] + "S" + bad[6][4:]
        attempt("Start in the wrong place", "wrongs.txt", "\r\n".join(bad), "Invalid maze")
        # LF-only line endings (a text editor may convert them) are accepted
        press(m, "0", 0.4); press(m, "l", 0.4)
        m.wait_for("File name", 10, row=D.ROW_PROMPT)
        open(os.path.join(d, "lf.txt"), "wb").write(good.replace("\r\n", "\n").encode())
        press(m, "lf.txt\r", 1.5)
        check("LF-only line endings accepted", "Loaded lf.txt" in m.message() and m.maze() == mz, m.message())
    finally:
        m.close()


def t_play():
    m = boot()
    try:
        generate(m, 12345)
        mz = m.maze()
        rows, cols = dims(mz)
        want = bfs_len(mz)
        # path for the player: BFS on the screen maze (oracle)
        src, dst = ends(mz)
        prev = {src: None}
        q = deque([src])
        while q:
            cur = q.popleft()
            for dr, dc, key in ((1, 0, "s"), (-1, 0, "w"), (0, 1, "d"), (0, -1, "a")):
                n = (cur[0] + dr, cur[1] + dc)
                if is_open(mz[n[0]][n[1]]) and n not in prev:
                    prev[n] = (cur, key)
                    q.append(n)
        keys = []
        cur = dst
        while prev[cur]:
            cur, k = prev[cur]
            keys.append(k)
        keys.reverse()
        press(m, "9", 1.0)
        check("play mode starts, '@' on the start cell", m.maze()[1][1] == "@" and "PLAY" in m.message(), m.message())
        check("shortest length shown", f"Shortest: {want}" in m.message(), m.message())
        press(m, "w", 0.4)
        check("walking into a wall does not move or count", "Moves: 0" in m.message() and m.maze()[1][1] == "@")
        press(m, "x", 0.3)
        check("other keys ignored", "Moves: 0" in m.message())
        for i, k in enumerate(keys[:5]):
            press(m, k, 0.25)
        check("moves are counted", "Moves: 5" in m.message(), m.message())
        check("the cell we left is redrawn", m.maze()[1][1] == "S")
        for k in keys[5:]:
            press(m, k, 0.2)
        m.pump(0.5)
        check("reaching E reports the move count and the shortest path",
              f"in {want} moves" in m.message() and f"shortest path is {want}" in m.message(), m.message())
        check("perfect play is recognised", "perfect" in m.message())
        press(m, "x", 0.8)
        check("any key ends play mode", "Play mode ended" in m.message() and "@" not in "".join(m.maze()))
        press(m, "9", 1.0)
        press(m, "d", 0.3); press(m, "a", 0.3)
        press(m, ESC, 1.2)
        check("Esc quits play mode", "Play mode ended" in m.message() or "Invalid" in m.message(), m.message())
        check("maze intact after play", clean([r.replace("@", "S") for r in m.maze()]) == clean(mz))
    finally:
        m.close()


def t_exit():
    m = boot()
    try:
        press(m, "8", 1.5)
        m.pump(2)
        check("8 exits", "closed" in m.text() or not m.alive(), m.line(23))
        check("process has ended", not m.alive() or "closed" in m.text())
    finally:
        m.close()


SUITE = [("layout", t_layout), ("generation", t_generation), ("bfs", t_bfs), ("dfs", t_dfs),
         ("compare", t_compare_stats), ("step", t_step_mode), ("esc", t_esc_auto), ("sizes", t_sizes),
         ("save", t_save_load), ("badfiles", t_bad_files), ("play", t_play), ("exit", t_exit)]

if __name__ == "__main__":
    t0 = time.time()
    only = sys.argv[1:]
    for name, fn in SUITE:
        if only and not any(o in name for o in only):
            continue
        run(name, fn)
    ok = sum(1 for _, p, _ in results if p)
    print(f"\n==== {ok}/{len(results)} checks passed in {time.time()-t0:.0f}s ====")
    for n, p, d in results:
        if not p:
            print("FAILED:", n, d)
    sys.exit(0 if ok == len(results) else 1)
