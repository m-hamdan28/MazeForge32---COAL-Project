; =============================================================================
; grid.asm - the shared maze data and the maze size presets
;
;   Grid     one byte per cell: wall, open, start, exit, explored, path
;   VisMark  one byte per cell: 1 once generation / search has reached the cell
;   Parent   one DWORD per cell: index of the cell the search came from
;
; The cell at row r, column c is at index  r * MazeCols + c  (MUL); the reverse
; mapping uses one DIV.  MazeRows / MazeCols change with the chosen preset.
; Register contract: every procedure preserves all registers except the
; documented outputs (EAX, and EDX for IndexToRowCol).
; =============================================================================
INCLUDE mazeforge.inc

.data
Grid        BYTE  MAX_CELLS DUP(0)
VisMark     BYTE  MAX_CELLS DUP(0)
Parent      DWORD MAX_CELLS DUP(0FFFFFFFFh)

MazeRows    DWORD 11
MazeCols    DWORD 21
CellCount   DWORD 231
SizeIdx     DWORD 1
StartIdx    DWORD 22                    ; (1,1)
ExitIdx     DWORD 208                   ; (rows-2, cols-2)
AnimDelay   DWORD 40

; size presets (all odd so rooms sit on odd rows / columns and the border is wall)
SizeRows    DWORD  9, 11, 15
SizeCols    DWORD 15, 21, 25
SizeDelays  DWORD 60, 40, 25            ; animation pause in ms per preset
szSmall     BYTE "Small",0
szMedium    BYTE "Medium",0
szLarge     BYTE "Large",0
SizeNames   DWORD OFFSET szSmall, OFFSET szMedium, OFFSET szLarge

.code

; ---------------------------------------------------------------------------
; SetSize: select preset 0 / 1 / 2 and derive every dimension-dependent value
; ---------------------------------------------------------------------------
SetSize PROC USES eax ebx edx, newIdx:DWORD
    mov  ebx, newIdx
    mov  SizeIdx, ebx
    mov  eax, SizeRows[ebx*4]           ; look-up tables, scaled-index addressing
    mov  MazeRows, eax
    mov  eax, SizeCols[ebx*4]
    mov  MazeCols, eax
    mov  eax, SizeDelays[ebx*4]
    mov  AnimDelay, eax
    mov  eax, MazeRows
    mul  MazeCols                       ; cells = rows * cols
    mov  CellCount, eax
    mov  eax, MazeCols                  ; start = (1,1)  ->  cols + 1
    inc  eax
    mov  StartIdx, eax
    mov  eax, MazeRows                  ; exit = (rows-2, cols-2)
    sub  eax, 2
    mul  MazeCols
    add  eax, MazeCols
    sub  eax, 2
    mov  ExitIdx, eax
    ret
SetSize ENDP

; ---------------------------------------------------------------------------
; CellIndex: eax = row * MazeCols + col
; ---------------------------------------------------------------------------
CellIndex PROC USES edx, row:DWORD, col:DWORD
    mov  eax, row
    mul  MazeCols                       ; edx:eax = row * cols
    add  eax, col
    ret
CellIndex ENDP

; ---------------------------------------------------------------------------
; IndexToRowCol: eax = row (quotient), edx = col (remainder)
; ---------------------------------------------------------------------------
IndexToRowCol PROC, idx:DWORD
    mov  eax, idx
    xor  edx, edx                       ; clear EDX before DIV
    div  MazeCols
    ret
IndexToRowCol ENDP

; ---------------------------------------------------------------------------
; OpenCell: a wall becomes an open passage; Start / Exit keep their code
; ---------------------------------------------------------------------------
OpenCell PROC USES esi, idx:DWORD
    mov  esi, idx
    cmp  Grid[esi], C_WALL
    jne  oc_done
    mov  Grid[esi], C_OPEN
oc_done:
    ret
OpenCell ENDP

; ---------------------------------------------------------------------------
; InitMaze: every cell a wall, visited marks and parents cleared; S and E placed
; ---------------------------------------------------------------------------
InitMaze PROC USES eax ecx edi
    cld
    mov  edi, OFFSET Grid
    mov  ecx, MAX_CELLS
    mov  al, C_WALL
    rep  stosb
    mov  edi, OFFSET VisMark
    mov  ecx, MAX_CELLS
    xor  al, al
    rep  stosb
    mov  edi, OFFSET Parent
    mov  ecx, MAX_CELLS
    mov  eax, 0FFFFFFFFh
    rep  stosd
    mov  eax, StartIdx
    mov  Grid[eax], C_START
    mov  eax, ExitIdx
    mov  Grid[eax], C_EXIT
    ret
InitMaze ENDP

; ---------------------------------------------------------------------------
; ClearSolution: explored and path cells become open again; the visited marks
; and parent links are reset so a new search starts from a clean maze.
; ---------------------------------------------------------------------------
ClearSolution PROC USES eax ecx esi edi
    mov  esi, OFFSET Grid
    mov  ecx, MAX_CELLS
cs_loop:
    mov  al, [esi]
    cmp  al, C_EXPLORED
    je   cs_open
    cmp  al, C_PATH
    jne  cs_next
cs_open:
    mov  BYTE PTR [esi], C_OPEN
cs_next:
    inc  esi
    loop cs_loop
    cld
    mov  edi, OFFSET VisMark
    mov  ecx, MAX_CELLS
    xor  al, al
    rep  stosb
    mov  edi, OFFSET Parent
    mov  ecx, MAX_CELLS
    mov  eax, 0FFFFFFFFh
    rep  stosd
    ret
ClearSolution ENDP

END
