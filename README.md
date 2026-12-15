# MazeForge32 — Ultimate Maze Solver

A console-based maze generator and solver written in **32-bit x86 Assembly (MASM + Irvine32)**. It generates random mazes, solves them with **BFS and DFS**, visualizes the search step by step in a retro DOS-style console UI, and compares both algorithms with real numbers.

Built as the semester project for **Computer Organization & Assembly Language (COAL)** at FAST-NUCES Karachi.

## Team

| Member | Role |
| --- | --- |
| **Muhammad Hamdan** | Team leader |
| Ayesha Nehal | Team member |
| Mohsina Zeeshan | Team member |

## Features

- **Maze generation** — randomized generation with seed control, so any maze can be reproduced exactly by re-entering its seed
- **Two solvers** — Breadth-First Search (BFS, queue-based, shortest path) and Depth-First Search (DFS, stack-based)
- **BFS vs DFS comparison mode** — run both on the same maze and compare path length, cells explored and time
- **Step-by-step execution** — watch the search expand cell by cell (Space key to advance)
- **Live visualization** — walls `#`, start `S`, exit `E`, shortest path `*`, explored cells `.`, with queue/stack work-list panels
- **Timer and statistics** — execution time, path length, explored-cell count and verdict panel after every solve
- **Maze size selection** — multiple difficulty sizes
- **Playable mode** — navigate the maze yourself with WASD keys
- **Save / load** — store a generated maze to a file and load it back later

## Sample result (seed 42, Medium)

| Algorithm | Path length |
| --- | --- |
| BFS | **34 steps** (shortest path) |
| DFS | 62 steps |

Same maze, same start and exit — BFS guarantees the shortest route, DFS finds *a* route. That difference is exactly what the comparison mode is built to show.

## How it works

- The maze is stored as a grid of cell codes (wall, path, start, exit, visited, solution) in memory.
- Generation carves passages using a randomized algorithm driven by a seeded pseudo-random generator, so a seed always reproduces the same maze.
- BFS explores level by level using a queue and records parent links; backtracking those links from the exit gives the shortest path.
- DFS explores depth-first using an explicit stack; it reaches the exit quickly but usually with a longer path.
- Rendering is done cell by cell with Irvine32 console routines — colors, cursor positioning and panels are all drawn manually in Assembly.

## Project structure

- `src/main.asm` — entry point, menu loop and mode control
- `src/generate.asm` — maze generation (seeded)
- `src/solve.asm` — BFS and DFS solvers, comparison logic
- `src/draw.asm` — console rendering: maze, panels, menus, statistics
- `src/grid.asm` — grid storage and cell access helpers
- `src/fileio.asm` — save / load maze files
- `src/mazeforge.inc` — shared constants, structures and declarations

~2,800 lines of Assembly across 7 source files.

## Build and run

Requirements: Windows, Visual Studio with MASM build tools (or `ml.exe` / `link.exe`), and the Irvine32 library.

1. Create a new **32-bit (x86)** MASM project in Visual Studio.
2. Add all files from `src/` to the project and enable **Microsoft Macro Assembler** build customization.
3. Add the Irvine32 include and library paths (`Irvine32.inc`, `Irvine32.lib`) to the project settings.
4. Build and run — the console menu opens; pick a maze size and seed, generate, then solve with BFS, DFS, or compare both.

## What I learned

- How queues and stacks behave at the register/memory level — BFS and DFS stop being diagrams and become data you push, pop and index yourself.
- Manual memory layout: representing a 2D grid, parent tracking and visited states without any high-level containers.
- Console UI engineering in Assembly: cursor control, color attributes and redrawing only what changed.
- Leading a 3-person team project end to end — design, implementation, testing and presentation.

---

*COAL semester project — FAST-NUCES Karachi, BS Artificial Intelligence.*
