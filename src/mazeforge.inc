; =============================================================================
; mazeforge.inc  -  MazeForge32 "Ultimate Maze Solver" : shared contract
; Constants, cell codes, colours, PROTO declarations and EXTERNDEF variables.
; Declarations only (no code, no storage).  Included by every module.
; =============================================================================
INCLUDE Irvine32.inc

; ----------------------------------------------- limits (largest preset) -----
MAX_ROWS    = 15
MAX_COLS    = 25
MAX_CELLS   = MAX_ROWS * MAX_COLS       ; 375: every array is sized for this
QCAP        = MAX_CELLS                 ; circular BFS queue capacity
DCAP        = MAX_CELLS * 4             ; DFS stack capacity (a cell can be pushed
                                        ; once per neighbour, at most 4 times)
NUM_SIZES   = 3                         ; Small, Medium, Large
CELLW       = 2                         ; console columns per maze cell

; --------------------------------------------- fixed 80 x 25 screen layout ---
GRID_X      = 1                         ; console column of maze column 0
GRID_Y      = 2                         ; console row of maze row 0
PANEL_X     = 53                        ; side panels start here (26 wide)
PANEL_W     = 26
ROW_TITLE   = 0
ROW_INFO    = 1                         ; subtitle + size / seed
ROW_LEGEND  = 2                         ; rows 2-5
ROW_STATS   = 6                         ; rows 6-10
ROW_ALGO    = 11                        ; rows 11-14
ROW_WORK    = 15                        ; rows 15-16  (queue / stack contents)
ROW_MENU    = 17                        ; "Menu:" header, items on rows 18-22
ROW_MSG     = 23                        ; message line
ROW_PROMPT  = 24                        ; "Enter your choice:" line
MSG_W       = 78

; ------------------------------------------------------------- cell codes ----
; one byte per cell in the grid array
C_WALL      = 0                         ; '#'
C_OPEN      = 1                         ; ' '
C_START     = 2                         ; 'S'
C_EXIT      = 3                         ; 'E'
C_EXPLORED  = 4                         ; '.'
C_PATH      = 5                         ; '*'

ALGO_NONE   = 0
ALGO_BFS    = 1
ALGO_DFS    = 2

SOLVE_NONE  = 0                         ; search finished, exit not reachable
SOLVE_FOUND = 1
SOLVE_ABORT = 2                         ; user pressed Esc

; ---------------------------------------------- console colour attributes ----
; attribute = foreground + 16 * background
ATTR_WALL     = 07h
ATTR_OPEN     = 07h
ATTR_START    = 0Ah                     ; bright green
ATTR_EXIT     = 0Ch                     ; bright red
ATTR_EXPLORED = 0Bh                     ; bright cyan
ATTR_PATH     = 0Eh                     ; bright yellow
ATTR_PLAYER   = 0Dh                     ; bright magenta
ATTR_TITLE    = 1Eh                     ; yellow on blue
ATTR_SUBTITLE = 0Bh
ATTR_HDR_LEG  = 0Bh                     ; "Legend:" header
ATTR_HDR_STAT = 0Ah                     ; "Statistics:" header
ATTR_HDR_ALGO = 0Dh                     ; "Algorithms:" header
ATTR_HDR_MENU = 0Bh
ATTR_LABEL    = 07h
ATTR_VALUE    = 0Eh
ATTR_KEY      = 0Eh                     ; menu numbers
ATTR_TEXT     = 0Fh                     ; menu text
ATTR_INFO     = 0Bh
ATTR_OK       = 0Ah
ATTR_ERR      = 0Ch
ATTR_PROMPT   = 0Ah

; -------------------------------------------------- keyboard virtual keys ----
MF_VK_LEFT  = 25h
MF_VK_UP    = 26h
MF_VK_RIGHT = 27h
MF_VK_DOWN  = 28h

; ------------------------------------------------------- text file errors ----
ERR_OK      = 0
ERR_OPEN    = 1
ERR_EMPTY   = 2
ERR_HEADER  = 3
ERR_SIZE    = 4
ERR_ROWS    = 5
ERR_CELLS   = 6
ERR_IO      = 7
FILE_BUFSZ  = 1024

; =========================================================== PROTOtypes ======
; ---- grid.asm : shared maze data, index arithmetic, presets
SetSize         PROTO, newIdx:DWORD
CellIndex       PROTO, row:DWORD, col:DWORD         ; eax = row * MazeCols + col
IndexToRowCol   PROTO, idx:DWORD                    ; eax = row, edx = col
OpenCell        PROTO, idx:DWORD                    ; wall -> open (S / E kept)
InitMaze        PROTO                               ; all walls, S and E placed
ClearSolution   PROTO                               ; remove '.' and '*', reset arrays

; ---- generate.asm : seeded random numbers + stack-based DFS carving
SetSeed         PROTO, newSeed:DWORD
NextRand        PROTO                               ; eax = 16 random bits
RandBelow       PROTO, n:DWORD                      ; eax = 0 .. n-1
CollectNeighbors PROTO, fromIdx:DWORD, pList:PTR DWORD ; eax = count
GenerateMaze    PROTO                               ; timed, silent

; ---- solve.asm : BFS (circular queue) and DFS (stack)
Enqueue         PROTO, idx:DWORD
Dequeue         PROTO                               ; eax = oldest cell
DPush           PROTO, idx:DWORD
DPop            PROTO                               ; eax = newest cell
SolveMaze       PROTO, algo:DWORD, visual:DWORD     ; eax = SOLVE_xxx
TracePath       PROTO, visual:DWORD
ResetRun        PROTO                               ; zero the live counters
ResetCounters   PROTO                               ; also forget BFS/DFS results

; ---- draw.asm : display and statistics
WriteDecPad     PROTO, val:DWORD, fieldw:DWORD
GotoRC          PROTO, row:DWORD, col:DWORD
CellLook        PROTO, cellCode:DWORD               ; eax = attribute, edx = character
DrawCellAt      PROTO, idx:DWORD
DrawPlayer      PROTO, idx:DWORD
DrawMaze        PROTO
DrawTitle       PROTO
DrawInfo        PROTO
DrawLegend      PROTO
DrawStats       PROTO
DrawAlgo        PROTO
DrawWorkList    PROTO
DrawPanels      PROTO
DrawMenu        PROTO
DrawPrompt      PROTO
EchoKey         PROTO, keyChar:DWORD
DrawScreen      PROTO
ClearScreen     PROTO
MsgBegin        PROTO, attr:DWORD
ShowMessage     PROTO, pMsg:PTR BYTE, attr:DWORD
PromptBegin     PROTO, pPrompt:PTR BYTE
SetCursorVisible PROTO, visible:DWORD
ShowResults     PROTO, withVerdict:DWORD

; ---- fileio.asm : plain-text save / load
SaveMaze        PROTO, pName:PTR BYTE               ; eax = ERR_xxx
LoadMaze        PROTO, pName:PTR BYTE               ; eax = ERR_xxx
ShowFileError   PROTO, errCode:DWORD

; ---- main.asm : menu, keyboard, animation control
GetKey          PROTO                               ; ZF=1 none; else eax=ASCII, edx=VK
SetInputMode    PROTO, rawMode:DWORD
AnimStep        PROTO                               ; eax = 1 when the user pressed Esc

; ====================================================== shared variables =====
EXTERNDEF Grid:BYTE             ; grid.asm   one code byte per cell
EXTERNDEF VisMark:BYTE          ; grid.asm   visited marks
EXTERNDEF Parent:DWORD          ; grid.asm   cell each cell was reached from
EXTERNDEF MazeRows:DWORD        ; grid.asm
EXTERNDEF MazeCols:DWORD        ; grid.asm
EXTERNDEF CellCount:DWORD       ; grid.asm
EXTERNDEF SizeIdx:DWORD         ; grid.asm   0 small, 1 medium, 2 large
EXTERNDEF StartIdx:DWORD        ; grid.asm
EXTERNDEF ExitIdx:DWORD         ; grid.asm
EXTERNDEF AnimDelay:DWORD       ; grid.asm   ms between animation steps
EXTERNDEF SizeRows:DWORD        ; grid.asm   preset tables
EXTERNDEF SizeCols:DWORD        ; grid.asm
EXTERNDEF SizeNames:DWORD       ; grid.asm   pointers to "Small" "Medium" "Large"
EXTERNDEF Seed:DWORD            ; generate.asm  RNG state
EXTERNDEF MazeSeed:DWORD        ; generate.asm  seed the maze was built from
EXTERNDEF GenMs:DWORD           ; generate.asm  generation time
EXTERNDEF GenMaxDepth:DWORD     ; generate.asm  deepest carving stack
EXTERNDEF Queue:DWORD           ; solve.asm  circular BFS queue
EXTERNDEF QHead:DWORD           ; solve.asm
EXTERNDEF QCount:DWORD          ; solve.asm
EXTERNDEF DStack:DWORD          ; solve.asm  DFS stack
EXTERNDEF DTop:DWORD            ; solve.asm
EXTERNDEF VisitedCount:DWORD    ; solve.asm  live counters of the last run
EXTERNDEF PathLen:DWORD         ; solve.asm
EXTERNDEF SolveMs:DWORD         ; solve.asm
EXTERNDEF PausedMs:DWORD        ; solve.asm  time spent waiting (excluded from SolveMs)
EXTERNDEF CurAlgo:DWORD         ; solve.asm
EXTERNDEF ResValid:DWORD        ; solve.asm  results per algorithm (index 1 = BFS, 2 = DFS)
EXTERNDEF ResVisited:DWORD      ; solve.asm
EXTERNDEF ResPath:DWORD         ; solve.asm
EXTERNDEF ResMs:DWORD           ; solve.asm
EXTERNDEF StepMode:DWORD        ; main.asm   1 = wait for Space before each step
