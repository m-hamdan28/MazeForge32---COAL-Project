; =============================================================================
; solve.asm - BFS (circular queue), DFS (array stack), parent recording, path
;             reconstruction, counters and per-algorithm results
;
;  BFS  takes cells from the HEAD of a circular queue (first in, first out) and
;       adds newly found neighbours at the TAIL.  All cells one step away are
;       processed before cells two steps away, so the first time E is reached
;       the route recorded in Parent[] is a shortest one.  A cell is marked
;       visited when it is enqueued, so it enters the queue at most once.
;  DFS  pushes neighbours on an array stack and pops the newest one, following
;       one route deeply before backtracking.  A cell is marked visited when it
;       is popped (a cell may sit on the stack more than once).
;
; Timer: GetMseconds when the search starts and when E is reached.  Time spent
; waiting for the user or in the animation delay (PausedMs) is subtracted, so
; SolveMs is the time the search itself needed.
; =============================================================================
INCLUDE mazeforge.inc

.data
Queue        DWORD QCAP DUP(0)          ; circular queue of cell indexes
QHead        DWORD 0                    ; next item to remove
QTail        DWORD 0                    ; next free slot
QCount       DWORD 0                    ; items currently in the queue
DStack       DWORD DCAP DUP(0)          ; DFS stack of cell indexes
DTop         DWORD 0                    ; number of entries on the DFS stack

VisitedCount DWORD 0                    ; cells visited by the last run
PathLen      DWORD 0                    ; steps on the traced path
SolveMs      DWORD 0                    ; search time in ms
PausedMs     DWORD 0                    ; waiting / animation time (set by AnimStep)
CurAlgo      DWORD ALGO_NONE

; results of the last BFS (index 1) and DFS (index 2) run on the current maze
ResValid     DWORD 0, 0, 0
ResVisited   DWORD 0, 0, 0
ResPath      DWORD 0, 0, 0
ResMs        DWORD 0, 0, 0

; neighbour offsets in the 1-D array: up, down, left, right (first two are
; filled in with -cols / +cols at the start of every search)
Delta        SDWORD 0, 0, -1, 1


.code

; ---------------------------------------------------------------------------
; Circular queue: head and tail wrap around at QCAP
; ---------------------------------------------------------------------------
Enqueue PROC USES eax ebx, idx:DWORD
    mov  ebx, QTail
    mov  eax, idx
    mov  Queue[ebx*4], eax
    inc  ebx
    cmp  ebx, QCAP
    jb   eq_ok
    xor  ebx, ebx                       ; wrap around to slot 0
eq_ok:
    mov  QTail, ebx
    inc  QCount
    ret
Enqueue ENDP

Dequeue PROC USES ebx                   ; eax = oldest cell
    mov  ebx, QHead
    mov  eax, Queue[ebx*4]
    inc  ebx
    cmp  ebx, QCAP
    jb   dq_ok
    xor  ebx, ebx
dq_ok:
    mov  QHead, ebx
    dec  QCount
    ret
Dequeue ENDP

; ---------------------------------------------------------------------------
; DFS stack
; ---------------------------------------------------------------------------
DPush PROC USES eax ebx, idx:DWORD
    mov  ebx, DTop
    cmp  ebx, DCAP                      ; cannot happen: capacity = 4 pushes / cell
    jae  dpu_done
    mov  eax, idx
    mov  DStack[ebx*4], eax
    inc  DTop
dpu_done:
    ret
DPush ENDP

DPop PROC USES ebx                      ; eax = newest cell
    dec  DTop
    mov  ebx, DTop
    mov  eax, DStack[ebx*4]
    ret
DPop ENDP

; ---------------------------------------------------------------------------
; Counters
; ---------------------------------------------------------------------------
ResetRun PROC
    mov  VisitedCount, 0
    mov  PathLen, 0
    mov  SolveMs, 0
    mov  PausedMs, 0
    mov  CurAlgo, ALGO_NONE
    mov  QHead, 0
    mov  QTail, 0
    mov  QCount, 0
    mov  DTop, 0
    ret
ResetRun ENDP

ResetCounters PROC USES eax ecx edi
    INVOKE ResetRun
    cld
    mov  edi, OFFSET ResValid           ; the four result tables are consecutive
    mov  ecx, 12
    xor  eax, eax
    rep  stosd
    ret
ResetCounters ENDP

; ---------------------------------------------------------------------------
; TracePath: walk the Parent[] links from E back to S.  Every cell on the chain
; becomes C_PATH ('*'); the number of steps is the shortest path length.
; ---------------------------------------------------------------------------
TracePath PROC USES eax ebx, visual:DWORD
    mov  PathLen, 0
    mov  ebx, ExitIdx
tp_loop:
    cmp  ebx, StartIdx
    je   tp_done
    inc  PathLen
    cmp  ebx, ExitIdx
    je   tp_next                        ; E keeps its own symbol
    mov  Grid[ebx], C_PATH
    cmp  visual, 0
    je   tp_next
    INVOKE DrawCellAt, ebx
    cmp  StepMode, 0
    jne  tp_next                        ; step mode: draw the path at once
    mov  eax, AnimDelay
    shr  eax, 1
    jz   tp_next
    call Delay                          ; short pause so the path "grows"
tp_next:
    mov  eax, Parent[ebx*4]
    cmp  eax, 0FFFFFFFFh                ; chain broken (cannot happen after a hit)
    je   tp_done
    mov  ebx, eax
    jmp  tp_loop
tp_done:
    cmp  visual, 0
    je   tp_exit
    INVOKE DrawStats
tp_exit:
    ret
TracePath ENDP

; ---------------------------------------------------------------------------
; SolveMaze: algo = ALGO_BFS or ALGO_DFS; visual = 1 draws every step.
; Returns eax = SOLVE_FOUND, SOLVE_NONE or SOLVE_ABORT (Esc pressed).
; ---------------------------------------------------------------------------
SolveMaze PROC USES ebx ecx esi edi, algo:DWORD, visual:DWORD
    LOCAL cur:DWORD, nb:DWORD, t0:DWORD, outcome:DWORD

    INVOKE ClearSolution                ; clean grid marks, visited marks, parents
    INVOKE ResetRun
    mov  eax, algo
    mov  CurAlgo, eax
    mov  eax, MazeCols                  ; neighbour offsets for this maze width
    neg  eax
    mov  Delta[0], eax
    mov  eax, MazeCols
    mov  Delta[4], eax

    call GetMseconds
    mov  t0, eax                        ; timer starts

    mov  esi, StartIdx
    cmp  algo, ALGO_BFS
    jne  sm_dfs_init
    mov  VisMark[esi], 1                ; BFS: mark when enqueued
    INVOKE Enqueue, esi
    jmp  sm_loop
sm_dfs_init:
    INVOKE DPush, esi

sm_loop:
    cmp  algo, ALGO_BFS
    jne  sm_take_dfs
    cmp  QCount, 0
    je   sm_nopath                      ; queue empty and E not reached
    INVOKE Dequeue                      ; oldest cell first
    mov  cur, eax
    jmp  sm_got
sm_take_dfs:
    cmp  DTop, 0
    je   sm_nopath
    INVOKE DPop                         ; newest cell first
    mov  cur, eax
    mov  esi, eax
    cmp  VisMark[esi], 0
    jne  sm_loop                        ; stale duplicate entry: skip it
    mov  VisMark[esi], 1                ; DFS: mark when visited
sm_got:
    inc  VisitedCount
    mov  esi, cur
    cmp  Grid[esi], C_OPEN
    jne  sm_nomark                      ; S and E keep their symbols
    mov  Grid[esi], C_EXPLORED
sm_nomark:
    cmp  visual, 0
    je   sm_check
    INVOKE DrawCellAt, cur              ; '.' appears
    INVOKE DrawStats
    INVOKE DrawWorkList                 ; queue / stack contents
    INVOKE AnimStep                     ; pause, or wait for Space; eax = 1 on Esc
    test eax, eax
    jnz  sm_abort
sm_check:
    mov  eax, cur
    cmp  eax, ExitIdx
    je   sm_found

    xor  ebx, ebx                       ; the four neighbours
sm_nb:
    mov  eax, cur
    add  eax, Delta[ebx*4]
    mov  nb, eax                        ; the border is wall: never leaves the array
    mov  esi, eax
    cmp  Grid[esi], C_WALL
    je   sm_nb_next
    cmp  VisMark[esi], 0
    jne  sm_nb_next
    mov  eax, cur
    mov  Parent[esi*4], eax             ; remember where we came from
    cmp  algo, ALGO_BFS
    jne  sm_nb_push
    mov  VisMark[esi], 1
    INVOKE Enqueue, nb                  ; BFS: add at the tail
    jmp  sm_nb_next
sm_nb_push:
    INVOKE DPush, nb                    ; DFS: push on the stack
sm_nb_next:
    inc  ebx
    cmp  ebx, 4
    jb   sm_nb
    jmp  sm_loop

sm_found:
    mov  outcome, SOLVE_FOUND
    jmp  sm_stop
sm_nopath:
    mov  outcome, SOLVE_NONE
sm_stop:
    call GetMseconds                    ; timer stops when E is reached
    sub  eax, t0
    sub  eax, PausedMs                  ; do not count waiting / animation time
    cmp  eax, 0
    jge  sm_time_ok
    xor  eax, eax
sm_time_ok:
    mov  SolveMs, eax
    cmp  outcome, SOLVE_FOUND
    jne  sm_store
    INVOKE TracePath, visual            ; parent array walked backwards
sm_store:
    mov  ebx, algo                      ; remember the result for the comparison
    mov  ResValid[ebx*4], 1
    mov  eax, VisitedCount
    mov  ResVisited[ebx*4], eax
    mov  eax, PathLen
    mov  ResPath[ebx*4], eax
    mov  eax, SolveMs
    mov  ResMs[ebx*4], eax
    mov  eax, outcome
    ret

sm_abort:
    mov  eax, SOLVE_ABORT
    ret
SolveMaze ENDP

END
