; =============================================================================
; generate.asm - seeded random numbers and the stack-based DFS maze generator
;
; Carving uses its own array-based stack (GStack / GTop) of room indexes:
;   push room -> look at the top -> carve to a random unvisited neighbour
;   (push it) or, at a dead end, pop.  Ends when the stack is empty, so every
;   room has been reached and the maze is fully connected.
; The hardware stack is still used by every PROC / INVOKE / USES.
;
; The whole run is timed with GetMseconds (generation time, in ms).  Nothing is
; drawn while carving: the display module draws the finished maze.
;
; AddLoops then opens a few extra walls.  A pure DFS maze has exactly one route
; between any two cells, so BFS and DFS would always find the same path; the
; extra openings create alternative routes (the maze stays fully connected) and
; make the BFS-versus-DFS comparison meaningful.
; =============================================================================
INCLUDE mazeforge.inc

.data
Seed        DWORD 1                     ; RNG state (advances while carving)
MazeSeed    DWORD 1                     ; seed the current maze was built from
GenMs       DWORD 0                     ; generation time in ms
GenMaxDepth DWORD 0                     ; deepest the carving stack has been
GStack      DWORD MAX_CELLS DUP(0)      ; array-based stack of room indexes
GTop        DWORD 0                     ; number of rooms on the stack

; direction tables: up, down, left, right - two squares at a time (room to room)
DirRow      SDWORD -2,  2,  0,  0
DirCol      SDWORD  0,  0, -2,  2

.code

; ---------------------------------------------------------------------------
; SetSeed: start a reproducible sequence
; ---------------------------------------------------------------------------
SetSeed PROC USES eax, newSeed:DWORD
    mov  eax, newSeed
    mov  Seed, eax
    mov  MazeSeed, eax
    ret
SetSeed ENDP

; ---------------------------------------------------------------------------
; NextRand: linear congruential generator (Numerical Recipes constants)
;   Seed = Seed * 1664525 + 1013904223 ;  returns the high 16 bits
; ---------------------------------------------------------------------------
NextRand PROC USES edx
    mov  eax, Seed
    mov  edx, 1664525
    mul  edx                            ; multiply (low 32 bits kept)
    add  eax, 1013904223
    mov  Seed, eax
    shr  eax, 16                        ; the high bits are the best ones
    ret
NextRand ENDP

; ---------------------------------------------------------------------------
; RandBelow: eax = random value in 0 .. n-1  (n > 0), via the DIV remainder
; ---------------------------------------------------------------------------
RandBelow PROC USES ecx edx, n:DWORD
    call NextRand
    xor  edx, edx                       ; clear EDX before DIV
    mov  ecx, n
    div  ecx
    mov  eax, edx
    ret
RandBelow ENDP

; ---------------------------------------------------------------------------
; The generation stack
; ---------------------------------------------------------------------------
GPush PROC USES eax ebx, idx:DWORD
    mov  ebx, GTop
    mov  eax, idx
    mov  GStack[ebx*4], eax             ; scaled-index addressing
    inc  GTop
    mov  eax, GTop
    cmp  eax, GenMaxDepth
    jbe  gp_done
    mov  GenMaxDepth, eax               ; remember the deepest the stack got
gp_done:
    ret
GPush ENDP

GPop PROC USES ebx                      ; eax = room taken off the stack
    dec  GTop
    mov  ebx, GTop
    mov  eax, GStack[ebx*4]
    ret
GPop ENDP

; ---------------------------------------------------------------------------
; CollectNeighbors: store the indexes of the not-yet-visited rooms that lie two
; squares away from room fromIdx (inside the border) in the DWORD array pList.
; Returns eax = how many were stored (0..4).  Signed compares for the bounds
; checks because the direction offsets can be negative.
; ---------------------------------------------------------------------------
CollectNeighbors PROC USES ebx ecx esi edi, fromIdx:DWORD, pList:PTR DWORD
    LOCAL row:DWORD, col:DWORD, n:DWORD, lastRow:DWORD, lastCol:DWORD
    INVOKE IndexToRowCol, fromIdx
    mov  row, eax
    mov  col, edx
    mov  eax, MazeRows
    sub  eax, 2
    mov  lastRow, eax                   ; innermost row / column
    mov  eax, MazeCols
    sub  eax, 2
    mov  lastCol, eax
    mov  n, 0
    xor  ecx, ecx                       ; direction counter 0..3
cn_dir:
    mov  eax, row
    add  eax, DirRow[ecx*4]
    mov  ebx, col
    add  ebx, DirCol[ecx*4]
    cmp  eax, 1
    jl   cn_next
    cmp  eax, lastRow
    jg   cn_next
    cmp  ebx, 1
    jl   cn_next
    cmp  ebx, lastCol
    jg   cn_next
    INVOKE CellIndex, eax, ebx
    mov  esi, eax
    cmp  VisMark[esi], 0
    jne  cn_next                        ; already visited
    mov  edi, pList
    mov  edx, n
    mov  [edi + edx*4], esi             ; append candidate
    inc  n
cn_next:
    inc  ecx
    cmp  ecx, 4
    jb   cn_dir
    mov  eax, n
    ret
CollectNeighbors ENDP

; ---------------------------------------------------------------------------
; AddLoops: open about one extra wall for every four rooms.  Only wall squares
; that separate two rooms are candidates (row + column is odd, inside the
; border), so the border stays solid and the maze stays fully connected.
; ---------------------------------------------------------------------------
AddLoops PROC USES eax ebx edx esi
    LOCAL rowV:DWORD, colV:DWORD, made:DWORD, tries:DWORD, want:DWORD
    mov  eax, MazeRows                  ; rooms = ((rows-1)/2) * ((cols-1)/2)
    dec  eax
    shr  eax, 1
    mov  ebx, MazeCols
    dec  ebx
    shr  ebx, 1
    mul  ebx
    shr  eax, 2                         ; one extra opening per four rooms
    mov  want, eax
    mov  made, 0
    mov  tries, 0
al_loop:
    mov  eax, made
    cmp  eax, want
    jae  al_done
    cmp  tries, 400                     ; safety limit
    jae  al_done
    inc  tries
    mov  eax, MazeRows
    sub  eax, 2
    INVOKE RandBelow, eax
    inc  eax                            ; 1 .. rows-2
    mov  rowV, eax
    mov  eax, MazeCols
    sub  eax, 2
    INVOKE RandBelow, eax
    inc  eax                            ; 1 .. cols-2
    mov  colV, eax
    mov  eax, rowV
    add  eax, colV
    test eax, 1
    jz   al_loop                        ; even sum = a room or a pillar
    INVOKE CellIndex, rowV, colV
    mov  esi, eax
    cmp  Grid[esi], C_WALL
    jne  al_loop
    mov  Grid[esi], C_OPEN              ; knock the wall down
    inc  made
    jmp  al_loop
al_done:
    ret
AddLoops ENDP

; ---------------------------------------------------------------------------
; GenerateMaze: build a new maze for the current size and seed; timed.
; ---------------------------------------------------------------------------
GenerateMaze PROC USES eax ebx ecx edi esi
    LOCAL nbrs[4]:DWORD
    LOCAL cur:DWORD, nxt:DWORD, cnt:DWORD, t0:DWORD

    call GetMseconds
    mov  t0, eax                        ; timer starts before carving

    INVOKE InitMaze                     ; walls everywhere, S and E placed
    mov  GTop, 0
    mov  GenMaxDepth, 0
    mov  eax, StartIdx
    mov  VisMark[eax], 1                ; start room is visited
    INVOKE GPush, StartIdx

gm_loop:
    cmp  GTop, 0
    je   gm_done                        ; stack empty: every room reached
    mov  ebx, GTop
    mov  eax, GStack[ebx*4 - 4]         ; look at the top without removing it
    mov  cur, eax
    lea  edi, nbrs
    INVOKE CollectNeighbors, cur, edi
    mov  cnt, eax
    test eax, eax
    jz   gm_back                        ; dead end -> backtrack

    INVOKE RandBelow, cnt               ; pick one unvisited neighbour
    mov  eax, nbrs[eax*4]
    mov  nxt, eax
    mov  eax, cur                       ; wall between the rooms = (a + b) / 2
    add  eax, nxt
    shr  eax, 1
    INVOKE OpenCell, eax
    INVOKE OpenCell, nxt
    mov  eax, nxt
    mov  VisMark[eax], 1
    INVOKE GPush, nxt                   ; remember where we have been
    jmp  gm_loop

gm_back:
    INVOKE GPop                         ; go back to the previous room
    jmp  gm_loop

gm_done:
    INVOKE AddLoops
    cld
    mov  edi, OFFSET VisMark            ; the search starts with clean marks
    mov  ecx, MAX_CELLS
    xor  al, al
    rep  stosb
    call GetMseconds                    ; timer stops after carving
    sub  eax, t0
    mov  GenMs, eax
    ret
GenerateMaze ENDP

END
