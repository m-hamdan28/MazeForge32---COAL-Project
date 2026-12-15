; =============================================================================
; draw.asm - display and statistics module
;
; Fixed 80 x 25 layout (never scrolls):
;   row 0        title bar                    row 1   subtitle + size + seed
;   rows 2-16    maze (left)  |  Legend / Statistics / Algorithms / queue-stack
;   rows 17-22   numbered menu                row 23  message line
;   row 24       "Enter your choice:"
; The module only reads the shared data; it never changes the maze.
; =============================================================================
INCLUDE mazeforge.inc

.data
; ---- cell appearance, indexed by cell code (look-up tables)
CodeAttr    DWORD ATTR_WALL, ATTR_OPEN, ATTR_START, ATTR_EXIT, ATTR_EXPLORED, ATTR_PATH
CodeChar    BYTE  '#', ' ', 'S', 'E', '.', '*'

; ---- title / info
ttlText     BYTE 22 DUP(' '),"MazeForge32 - Ultimate Maze Solver",22 DUP(' '),0
subText     BYTE "Generate - Solve - Learn",0
infSize     BYTE "Size: ",0
infOpen     BYTE " (",0
infX        BYTE "x",0
infSeed     BYTE ")  Seed: ",0
blankInfo   BYTE 48 DUP(' '),0
blankMsg    BYTE MSG_W DUP(' '),0
blankPanel  BYTE PANEL_W DUP(' '),0

; ---- legend panel
lgHdr       BYTE "Legend:",0
lgStart     BYTE " = Start   ",0
lgEnd       BYTE " = End",0
lgPath      BYTE " = Shortest Path",0
lgExp       BYTE " = Explored  ",0
lgWall      BYTE " = Wall",0

; ---- statistics panel
stHdr       BYTE "Statistics:",0
stVis       BYTE "Visited Cells: ",0
stPath      BYTE "Path Length:   ",0
stGen       BYTE "Gen Time:      ",0
stSolve     BYTE "Solve Time:    ",0
stMs        BYTE " ms",0

; ---- algorithms panel
alHdr       BYTE "Algorithms:",0
alGen       BYTE "Generation: DFS",0
alSolving   BYTE "Solving:    ",0
alMode      BYTE "Mode:       ",0
modeAuto    BYTE "Auto",0
modeStep    BYTE "Step (Space)",0
nameNone    BYTE "---",0
nameBfs     BYTE "BFS",0
nameDfs     BYTE "DFS",0
AlgoNames   DWORD OFFSET nameNone, OFFSET nameBfs, OFFSET nameDfs

; ---- queue / stack list
wlQueue     BYTE "Queue(",0
wlQueueEnd  BYTE ") head->",0
wlStack     BYTE "Stack(",0
wlStackEnd  BYTE ") top->",0
wlIdle      BYTE "Queue/Stack: idle",0
wlEmpty     BYTE "(empty)",0

; ---- menu
mnHdr       BYTE "Menu:",0
mn1         BYTE "Generate New Maze",0
mn2         BYTE "Solve with BFS",0
mn3         BYTE "Solve with DFS",0
mn4         BYTE "Compare BFS vs DFS",0
mn5         BYTE "Step-by-Step Mode",0
mn6         BYTE "View Statistics",0
mn7         BYTE "Change Maze Size",0
mn8         BYTE "Exit",0
mn9         BYTE "Play Maze (WASD)",0
mn0         BYTE "Save / Load Maze",0
prChoice    BYTE "Enter your choice: ",0

; ---- results / comparison screen
rsTitleStats BYTE "MazeForge32 - Statistics",0
rsTitleCmp  BYTE "MazeForge32 - BFS vs DFS comparison",0
rsMaze      BYTE "Maze: ",0
rsSeed      BYTE "    Seed: ",0
rsGen       BYTE "Generation time: ",0
rsDepth     BYTE " ms     Deepest stack while carving: ",0
rsColBfs    BYTE "BFS (queue)",0
rsColDfs    BYTE "DFS (stack)",0
rsRowVis    BYTE "Visited cells",0
rsRowPath   BYTE "Path length (steps)",0
rsRowMs     BYTE "Solve time (ms)",0
rsRowShort  BYTE "Always the shortest path?",0
rsYes       BYTE "     Always",0
rsNo        BYTE " Not always",0
rsDash      BYTE "          -",0
rsNote      BYTE "Run options 2, 3 or 4 on the menu to fill in this table.",0
rsV1a       BYTE "BFS found the shortest path; the DFS path is ",0
rsV1b       BYTE " steps longer.",0
rsV1c       BYTE "Both solvers found a path of ",0
rsV1d       BYTE " steps on this maze (BFS is never longer than DFS).",0
rsV2a       BYTE "DFS visited fewer cells (",0
rsV2b       BYTE "BFS visited fewer cells (",0
rsV2c       BYTE "Both solvers visited the same number of cells (",0
rsVs        BYTE " vs ",0
rsClose     BYTE ").",0
rsTeach1    BYTE "BFS spreads out level by level, so its first route to E is a shortest one.",0
rsTeach2    BYTE "DFS follows one route deeply before backtracking, so its route may be longer.",0
rsAnyKey    BYTE "Press any key to return to the menu.",0

ResTable    DWORD OFFSET ResVisited, OFFSET ResPath, OFFSET ResMs

.code

; ---------------------------------------------------------------------------
; Small output helpers
; ---------------------------------------------------------------------------
GotoRC PROC USES eax edx, row:DWORD, col:DWORD
    mov  eax, row
    mov  dh, al
    mov  eax, col
    mov  dl, al
    call Gotoxy
    ret
GotoRC ENDP

TextAt PROC USES eax edx, row:DWORD, col:DWORD, attr:DWORD, pStr:PTR BYTE
    INVOKE GotoRC, row, col
    mov  eax, attr
    call SetTextColor
    mov  edx, pStr
    call WriteString
    ret
TextAt ENDP

; WriteDecPad: print val right-aligned in a field of fieldw characters.
; The digits are counted with repeated DIV by 10.
WriteDecPad PROC USES eax ebx ecx edx, val:DWORD, fieldw:DWORD
    mov  eax, val
    mov  ebx, 1                         ; number of digits
    mov  ecx, 10
wdp_count:
    cmp  eax, 10
    jb   wdp_counted
    xor  edx, edx
    div  ecx
    inc  ebx
    jmp  wdp_count
wdp_counted:
    mov  ecx, fieldw
    sub  ecx, ebx
    jle  wdp_print                      ; signed: no padding needed
wdp_pad:
    mov  al, ' '
    call WriteChar
    loop wdp_pad
wdp_print:
    mov  eax, val
    call WriteDec
    ret
WriteDecPad ENDP

ClearScreen PROC USES eax
    mov  eax, ATTR_OPEN
    call SetTextColor
    call Clrscr
    ret
ClearScreen ENDP

; ---------------------------------------------------------------------------
; CellLook: eax = colour attribute, edx = character for a cell code
; ---------------------------------------------------------------------------
CellLook PROC USES ebx, cellCode:DWORD
    mov  ebx, cellCode
    mov  eax, CodeAttr[ebx*4]
    movzx edx, CodeChar[ebx]
    ret
CellLook ENDP

; PutGlyph: print glyph (+ CELLW-1 blanks) in the screen position of cell idx
PutGlyph PROC USES eax ebx ecx edx, idx:DWORD, attr:DWORD, glyph:DWORD
    LOCAL row:DWORD, col:DWORD
    INVOKE IndexToRowCol, idx           ; DIV: eax = row, edx = col
    mov  row, eax
    mov  col, edx
    mov  eax, attr
    call SetTextColor
    mov  eax, col
    mov  ebx, CELLW
    mul  ebx                            ; screen column = col * CELLW + GRID_X
    add  eax, GRID_X
    mov  ecx, eax
    mov  eax, row
    add  eax, GRID_Y
    INVOKE GotoRC, eax, ecx
    mov  eax, glyph
    call WriteChar
IF CELLW GT 1
    mov  ecx, CELLW - 1
pg_fill:
    mov  al, ' '
    call WriteChar
    loop pg_fill
ENDIF
    ret
PutGlyph ENDP

DrawCellAt PROC USES eax ebx edx, idx:DWORD
    mov  ebx, idx
    movzx ebx, Grid[ebx]
    INVOKE CellLook, ebx                ; eax = attribute, edx = character
    INVOKE PutGlyph, idx, eax, edx
    ret
DrawCellAt ENDP

DrawPlayer PROC, idx:DWORD
    INVOKE PutGlyph, idx, ATTR_PLAYER, '@'
    ret
DrawPlayer ENDP

DrawMaze PROC USES ecx
    xor  ecx, ecx
dm_loop:
    INVOKE DrawCellAt, ecx
    inc  ecx
    cmp  ecx, CellCount
    jb   dm_loop
    ret
DrawMaze ENDP

; ---------------------------------------------------------------------------
; Title bar and info line (size and seed under the title)
; ---------------------------------------------------------------------------
DrawTitle PROC
    INVOKE TextAt, ROW_TITLE, 1, ATTR_TITLE, ADDR ttlText
    INVOKE TextAt, ROW_INFO, 1, ATTR_SUBTITLE, ADDR subText
    ret
DrawTitle ENDP

DrawInfo PROC USES eax ebx edx
    INVOKE TextAt, ROW_INFO, 30, ATTR_LABEL, ADDR blankInfo
    INVOKE TextAt, ROW_INFO, 30, ATTR_LABEL, ADDR infSize
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  ebx, SizeIdx
    mov  edx, SizeNames[ebx*4]
    call WriteString
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET infOpen
    call WriteString
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  eax, MazeRows
    call WriteDec
    mov  edx, OFFSET infX
    call WriteString
    mov  eax, MazeCols
    call WriteDec
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET infSeed
    call WriteString
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  eax, MazeSeed
    call WriteDec
    ret
DrawInfo ENDP

; ---------------------------------------------------------------------------
; Legend panel (static)
; ---------------------------------------------------------------------------
DrawLegend PROC USES eax edx
    INVOKE TextAt, ROW_LEGEND, PANEL_X, ATTR_HDR_LEG, ADDR lgHdr

    INVOKE GotoRC, ROW_LEGEND + 1, PANEL_X
    mov  eax, ATTR_START
    call SetTextColor
    mov  al, 'S'
    call WriteChar
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET lgStart
    call WriteString
    mov  eax, ATTR_EXIT
    call SetTextColor
    mov  al, 'E'
    call WriteChar
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET lgEnd
    call WriteString

    INVOKE GotoRC, ROW_LEGEND + 2, PANEL_X
    mov  eax, ATTR_PATH
    call SetTextColor
    mov  al, '*'
    call WriteChar
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET lgPath
    call WriteString

    INVOKE GotoRC, ROW_LEGEND + 3, PANEL_X
    mov  eax, ATTR_EXPLORED
    call SetTextColor
    mov  al, '.'
    call WriteChar
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET lgExp
    call WriteString
    mov  eax, ATTR_WALL
    call SetTextColor
    mov  al, '#'
    call WriteChar
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET lgWall
    call WriteString
    ret
DrawLegend ENDP

; ---------------------------------------------------------------------------
; Statistics panel: visited cells, path length, generation and solving time
; ---------------------------------------------------------------------------
DrawStats PROC USES eax edx
    INVOKE TextAt, ROW_STATS, PANEL_X, ATTR_HDR_STAT, ADDR stHdr

    INVOKE TextAt, ROW_STATS + 1, PANEL_X, ATTR_LABEL, ADDR stVis
    mov  eax, ATTR_VALUE
    call SetTextColor
    INVOKE WriteDecPad, VisitedCount, 5

    INVOKE TextAt, ROW_STATS + 2, PANEL_X, ATTR_LABEL, ADDR stPath
    mov  eax, ATTR_VALUE
    call SetTextColor
    INVOKE WriteDecPad, PathLen, 5

    INVOKE TextAt, ROW_STATS + 3, PANEL_X, ATTR_LABEL, ADDR stGen
    mov  eax, ATTR_VALUE
    call SetTextColor
    INVOKE WriteDecPad, GenMs, 5
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET stMs
    call WriteString

    INVOKE TextAt, ROW_STATS + 4, PANEL_X, ATTR_LABEL, ADDR stSolve
    mov  eax, ATTR_VALUE
    call SetTextColor
    INVOKE WriteDecPad, SolveMs, 5
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET stMs
    call WriteString
    ret
DrawStats ENDP

; ---------------------------------------------------------------------------
; Algorithms panel
; ---------------------------------------------------------------------------
DrawAlgo PROC USES eax ebx edx
    INVOKE TextAt, ROW_ALGO, PANEL_X, ATTR_HDR_ALGO, ADDR alHdr
    INVOKE TextAt, ROW_ALGO + 1, PANEL_X, ATTR_LABEL, ADDR alGen

    INVOKE TextAt, ROW_ALGO + 2, PANEL_X, ATTR_LABEL, ADDR alSolving
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  ebx, CurAlgo
    mov  edx, AlgoNames[ebx*4]          ; look-up table
    call WriteString

    INVOKE TextAt, ROW_ALGO + 3, PANEL_X, ATTR_LABEL, ADDR alMode
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  edx, OFFSET modeAuto
    cmp  StepMode, 0
    je   da_mode
    mov  edx, OFFSET modeStep
da_mode:
    call WriteString
    mov  al, ' '                        ; wipe the tail of the longer text
    call WriteChar
    call WriteChar
    call WriteChar
    call WriteChar
    call WriteChar
    call WriteChar
    call WriteChar
    call WriteChar
    ret
DrawAlgo ENDP

; ---------------------------------------------------------------------------
; Queue / stack contents (first four entries as "row,col")
; ---------------------------------------------------------------------------
WriteRC PROC USES eax edx, idx:DWORD
    INVOKE IndexToRowCol, idx
    push edx                            ; keep the column across the call
    call WriteDec                       ; row (EAX)
    mov  al, ','
    call WriteChar
    pop  eax
    call WriteDec                       ; column
    mov  al, ' '
    call WriteChar
    ret
WriteRC ENDP

DrawWorkList PROC USES eax ebx ecx edx esi
    INVOKE TextAt, ROW_WORK, PANEL_X, ATTR_LABEL, ADDR blankPanel
    INVOKE TextAt, ROW_WORK + 1, PANEL_X, ATTR_LABEL, ADDR blankPanel
    cmp  CurAlgo, ALGO_BFS
    je   wl_bfs
    cmp  CurAlgo, ALGO_DFS
    je   wl_dfs
    INVOKE TextAt, ROW_WORK, PANEL_X, ATTR_LABEL, ADDR wlIdle
    ret

wl_bfs:                                 ; ---- BFS queue, head first
    INVOKE TextAt, ROW_WORK, PANEL_X, ATTR_LABEL, ADDR wlQueue
    mov  eax, ATTR_VALUE
    call SetTextColor
    INVOKE WriteDecPad, QCount, 3
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET wlQueueEnd
    call WriteString
    INVOKE GotoRC, ROW_WORK + 1, PANEL_X
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  ecx, QCount
    test ecx, ecx
    jz   wl_empty
    cmp  ecx, 4
    jbe  wl_bfs_n
    mov  ecx, 4
wl_bfs_n:
    xor  ebx, ebx
wl_bfs_loop:
    mov  eax, QHead                     ; circular: wrap past the end of the array
    add  eax, ebx
    cmp  eax, QCAP
    jb   wl_bfs_ok
    sub  eax, QCAP
wl_bfs_ok:
    mov  esi, Queue[eax*4]
    INVOKE WriteRC, esi
    inc  ebx
    cmp  ebx, ecx
    jb   wl_bfs_loop
    ret

wl_dfs:                                 ; ---- DFS stack, top first
    INVOKE TextAt, ROW_WORK, PANEL_X, ATTR_LABEL, ADDR wlStack
    mov  eax, ATTR_VALUE
    call SetTextColor
    INVOKE WriteDecPad, DTop, 3
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET wlStackEnd
    call WriteString
    INVOKE GotoRC, ROW_WORK + 1, PANEL_X
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  ecx, DTop
    test ecx, ecx
    jz   wl_empty
    cmp  ecx, 4
    jbe  wl_dfs_n
    mov  ecx, 4
wl_dfs_n:
    xor  ebx, ebx
wl_dfs_loop:
    mov  eax, DTop
    dec  eax
    sub  eax, ebx                       ; top, top-1, top-2 ...
    mov  esi, DStack[eax*4]
    INVOKE WriteRC, esi
    inc  ebx
    cmp  ebx, ecx
    jb   wl_dfs_loop
    ret

wl_empty:
    mov  edx, OFFSET wlEmpty
    call WriteString
    ret
DrawWorkList ENDP

DrawPanels PROC
    INVOKE DrawStats
    INVOKE DrawAlgo
    INVOKE DrawWorkList
    ret
DrawPanels ENDP

; ---------------------------------------------------------------------------
; Menu (rows 17-22) and the "Enter your choice" prompt (row 24)
; ---------------------------------------------------------------------------
MenuItem PROC USES eax edx, row:DWORD, col:DWORD, keyCh:DWORD, pText:PTR BYTE
    INVOKE GotoRC, row, col
    mov  eax, ATTR_KEY
    call SetTextColor
    mov  eax, keyCh
    call WriteChar
    mov  al, '.'
    call WriteChar
    mov  al, ' '
    call WriteChar
    mov  eax, ATTR_TEXT
    call SetTextColor
    mov  edx, pText
    call WriteString
    ret
MenuItem ENDP

DrawMenu PROC
    INVOKE TextAt, ROW_MENU, 1, ATTR_HDR_MENU, ADDR mnHdr
    INVOKE MenuItem, ROW_MENU + 1, 2,  '1', ADDR mn1
    INVOKE MenuItem, ROW_MENU + 2, 2,  '2', ADDR mn2
    INVOKE MenuItem, ROW_MENU + 3, 2,  '3', ADDR mn3
    INVOKE MenuItem, ROW_MENU + 4, 2,  '4', ADDR mn4
    INVOKE MenuItem, ROW_MENU + 1, 36, '5', ADDR mn5
    INVOKE MenuItem, ROW_MENU + 2, 36, '6', ADDR mn6
    INVOKE MenuItem, ROW_MENU + 3, 36, '7', ADDR mn7
    INVOKE MenuItem, ROW_MENU + 4, 36, '8', ADDR mn8
    INVOKE MenuItem, ROW_MENU + 5, 2,  '9', ADDR mn9
    INVOKE MenuItem, ROW_MENU + 5, 36, '0', ADDR mn0
    ret
DrawMenu ENDP

PromptBegin PROC, pPrompt:PTR BYTE
    INVOKE TextAt, ROW_PROMPT, 1, ATTR_OPEN, ADDR blankMsg
    INVOKE TextAt, ROW_PROMPT, 1, ATTR_PROMPT, pPrompt
    ret
PromptBegin ENDP

DrawPrompt PROC USES eax
    INVOKE PromptBegin, ADDR prChoice
    mov  eax, ATTR_KEY
    call SetTextColor
    mov  al, '_'
    call WriteChar
    ret
DrawPrompt ENDP

EchoKey PROC USES eax, keyChar:DWORD
    INVOKE GotoRC, ROW_PROMPT, 20
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  eax, keyChar
    call WriteChar
    ret
EchoKey ENDP

DrawScreen PROC
    INVOKE DrawTitle
    INVOKE DrawInfo
    INVOKE DrawMaze
    INVOKE DrawLegend
    INVOKE DrawPanels
    INVOKE DrawMenu
    ret
DrawScreen ENDP

; ---------------------------------------------------------------------------
; Message line: MsgBegin clears it and leaves the cursor + colour ready, so the
; caller can WriteString / WriteDec the pieces of a message.
; ---------------------------------------------------------------------------
MsgBegin PROC, attr:DWORD
    INVOKE TextAt, ROW_MSG, 1, ATTR_OPEN, ADDR blankMsg
    INVOKE GotoRC, ROW_MSG, 1
    push eax
    mov  eax, attr
    call SetTextColor
    pop  eax
    ret
MsgBegin ENDP

ShowMessage PROC USES edx, pMsg:PTR BYTE, attr:DWORD
    INVOKE MsgBegin, attr
    mov  edx, pMsg
    call WriteString
    ret
ShowMessage ENDP

; ---------------------------------------------------------------------------
; SetCursorVisible: Win32 API through INVOKE (visible = 0 hides the caret)
; ---------------------------------------------------------------------------
SetCursorVisible PROC USES eax, visible:DWORD
    LOCAL ci:CONSOLE_CURSOR_INFO, hOut:DWORD
    INVOKE GetStdHandle, STD_OUTPUT_HANDLE
    mov  hOut, eax
    mov  ci.dwSize, 25
    mov  eax, visible
    mov  ci.bVisible, eax
    INVOKE SetConsoleCursorInfo, hOut, ADDR ci
    ret
SetCursorVisible ENDP

; ---------------------------------------------------------------------------
; ShowResults: full-screen BFS / DFS table (visited cells, path length, time).
; withVerdict = 1 adds the comparison sentences (menu option 4); 0 is the plain
; statistics view (menu option 6).  The caller waits for a key and redraws.
; ---------------------------------------------------------------------------
ResCell PROC USES eax ebx edx esi, row:DWORD, col:DWORD, algo:DWORD, fieldNo:DWORD
    INVOKE GotoRC, row, col
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  ebx, algo
    cmp  ResValid[ebx*4], 0
    je   rc_dash
    mov  esi, fieldNo
    mov  esi, ResTable[esi*4]           ; table of tables
    INVOKE WriteDecPad, DWORD PTR [esi + ebx*4], 11
    ret
rc_dash:
    mov  edx, OFFSET rsDash
    call WriteString
    ret
ResCell ENDP

ShowResults PROC USES eax ebx ecx edx, withVerdict:DWORD
    LOCAL bPath:DWORD, dPath:DWORD, bVis:DWORD, dVis:DWORD
    INVOKE ClearScreen
    mov  edx, OFFSET rsTitleStats
    cmp  withVerdict, 0
    je   sr_title
    mov  edx, OFFSET rsTitleCmp
sr_title:
    INVOKE TextAt, 1, 2, ATTR_TITLE, edx

    INVOKE TextAt, 3, 2, ATTR_LABEL, ADDR rsMaze
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  ebx, SizeIdx
    mov  edx, SizeNames[ebx*4]
    call WriteString
    mov  al, ' '
    call WriteChar
    mov  al, '('
    call WriteChar
    mov  eax, MazeRows
    call WriteDec
    mov  al, 'x'
    call WriteChar
    mov  eax, MazeCols
    call WriteDec
    mov  al, ')'
    call WriteChar
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET rsSeed
    call WriteString
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  eax, MazeSeed
    call WriteDec

    INVOKE TextAt, 4, 2, ATTR_LABEL, ADDR rsGen
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  eax, GenMs
    call WriteDec
    mov  eax, ATTR_LABEL
    call SetTextColor
    mov  edx, OFFSET rsDepth
    call WriteString
    mov  eax, ATTR_VALUE
    call SetTextColor
    mov  eax, GenMaxDepth
    call WriteDec

    INVOKE TextAt, 6, 26, ATTR_HDR_STAT, ADDR rsColBfs
    INVOKE TextAt, 6, 40, ATTR_HDR_ALGO, ADDR rsColDfs
    INVOKE TextAt, 7,  2, ATTR_LABEL, ADDR rsRowVis
    INVOKE TextAt, 8,  2, ATTR_LABEL, ADDR rsRowPath
    INVOKE TextAt, 9,  2, ATTR_LABEL, ADDR rsRowMs
    INVOKE TextAt, 10, 2, ATTR_LABEL, ADDR rsRowShort

    INVOKE ResCell, 7, 26, ALGO_BFS, 0
    INVOKE ResCell, 7, 40, ALGO_DFS, 0
    INVOKE ResCell, 8, 26, ALGO_BFS, 1
    INVOKE ResCell, 8, 40, ALGO_DFS, 1
    INVOKE ResCell, 9, 26, ALGO_BFS, 2
    INVOKE ResCell, 9, 40, ALGO_DFS, 2
    INVOKE TextAt, 10, 26, ATTR_OK,  ADDR rsYes
    INVOKE TextAt, 10, 40, ATTR_ERR, ADDR rsNo

    cmp  withVerdict, 0
    je   sr_done
    cmp  ResValid[4], 0                 ; BFS result (index 1)
    je   sr_note
    cmp  ResValid[8], 0                 ; DFS result (index 2)
    je   sr_note
    mov  eax, ResPath[4]
    mov  bPath, eax
    mov  eax, ResPath[8]
    mov  dPath, eax
    mov  eax, ResVisited[4]
    mov  bVis, eax
    mov  eax, ResVisited[8]
    mov  dVis, eax

    ; ---- path length verdict
    mov  eax, dPath
    cmp  eax, bPath
    jbe  sr_same
    INVOKE TextAt, 12, 2, ATTR_OK, ADDR rsV1a
    mov  eax, dPath
    sub  eax, bPath
    call WriteDec
    mov  edx, OFFSET rsV1b
    call WriteString
    jmp  sr_visited
sr_same:
    INVOKE TextAt, 12, 2, ATTR_OK, ADDR rsV1c
    mov  eax, bPath
    call WriteDec
    mov  edx, OFFSET rsV1d
    call WriteString

    ; ---- visited cells verdict
sr_visited:
    mov  eax, dVis
    cmp  eax, bVis
    jb   sr_dfs_less
    ja   sr_bfs_less
    INVOKE TextAt, 13, 2, ATTR_INFO, ADDR rsV2c
    mov  eax, bVis
    call WriteDec
    mov  edx, OFFSET rsClose
    call WriteString
    jmp  sr_teach
sr_dfs_less:
    INVOKE TextAt, 13, 2, ATTR_INFO, ADDR rsV2a
    jmp  sr_visited_nums
sr_bfs_less:
    INVOKE TextAt, 13, 2, ATTR_INFO, ADDR rsV2b
sr_visited_nums:
    mov  eax, ATTR_INFO
    call SetTextColor
    mov  eax, dVis
    cmp  eax, bVis
    jb   sr_n1
    mov  eax, bVis                      ; BFS visited fewer: print BFS first
sr_n1:
    call WriteDec
    mov  edx, OFFSET rsVs
    call WriteString
    mov  eax, dVis
    cmp  eax, bVis
    jb   sr_n2
    mov  eax, dVis
    jmp  sr_n3
sr_n2:
    mov  eax, bVis                      ; DFS visited fewer: BFS count second
sr_n3:
    call WriteDec
    mov  edx, OFFSET rsClose
    call WriteString
sr_teach:
    INVOKE TextAt, 15, 2, ATTR_LABEL, ADDR rsTeach1
    INVOKE TextAt, 16, 2, ATTR_LABEL, ADDR rsTeach2
    jmp  sr_done
sr_note:
    INVOKE TextAt, 12, 2, ATTR_INFO, ADDR rsNote
sr_done:
    INVOKE TextAt, 23, 2, ATTR_PROMPT, ADDR rsAnyKey
    ret
ShowResults ENDP

END
