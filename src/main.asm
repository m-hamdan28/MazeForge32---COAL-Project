; =============================================================================
; main.asm - main menu and input module
;
; The only module that reads the keyboard.  It shows the numbered menu, reads
; the user's choice, seed, size and file names, and calls the other modules.
;   1 Generate New Maze   2 Solve with BFS   3 Solve with DFS   4 Compare
;   5 Step-by-Step Mode   6 View Statistics  7 Change Maze Size 8 Exit
;   9 Play Maze (WASD)    0 Save / Load Maze            (9 and 0 are optional)
; Menu keys are dispatched through a look-up table (KeyTable) and a jump table
; of procedure addresses (KeyHandlers).
; =============================================================================
INCLUDE mazeforge.inc

.data
StepMode      DWORD 0                   ; 1 = wait for Space before every step
LineBuf       BYTE  16 DUP(0)           ; typed seed
NameBuf       BYTE  64 DUP(0)           ; typed file name
DefaultName   BYTE  "maze.txt",0

KeyTable      BYTE '1','2','3','4','5','6','7','8','9','0'
KEYCOUNT      = LENGTHOF KeyTable
KeyHandlers   DWORD OFFSET DoGenerate,   OFFSET DoSolveBFS
              DWORD OFFSET DoSolveDFS,   OFFSET DoCompare
              DWORD OFFSET DoStepToggle, OFFSET DoViewStats
              DWORD OFFSET DoChangeSize, OFFSET DoExit
              DWORD OFFSET DoPlay,       OFFSET DoSaveLoad

promptSeed    BYTE "Seed (digits, Enter = random): ",0
promptSize    BYTE "Size: 1 = Small  2 = Medium  3 = Large  (Esc = cancel): ",0
promptSL      BYTE "Save (S) or Load (L)?  (any other key = cancel): ",0
promptName    BYTE "File name (Enter = maze.txt): ",0

msgWelcome    BYTE "Welcome! A maze is ready - choose 2 (BFS) or 3 (DFS) to watch it being solved.",0
msgInvalid    BYTE "Invalid choice - press a number from the menu (1-8, or 9 / 0)",0
msgBadSeed    BYTE "That is not a valid seed (digits only, up to 4294967295) - no maze generated",0
msgGenA       BYTE "New maze: seed ",0
msgGenB       BYTE ", generated in ",0
msgGenC       BYTE " ms.  Choose 2 or 3 to solve it.",0
msgRunning    BYTE "Searching...  (Esc = stop and return to the menu)",0
msgStepHelp   BYTE "STEP MODE:  Space = next step   Esc = stop and return to the menu",0
msgBfsFound   BYTE "BFS: shortest path found - ",0
msgDfsFound   BYTE "DFS: path found (not always the shortest) - ",0
msgSteps      BYTE " steps, ",0
msgCells      BYTE " cells visited, ",0
msgMs         BYTE " ms",0
msgNoPath     BYTE "No path from S to E in this maze",0
msgStopped    BYTE "Search stopped - maze restored",0
msgBoth       BYTE "Running BFS and DFS on the same maze...",0
msgCmpDone    BYTE "Comparison finished - option 6 shows the saved results again",0
msgStatsDone  BYTE "Back at the menu",0
msgStepOn     BYTE "Step-by-step mode ON: Space advances one step, Esc stops",0
msgStepOff    BYTE "Step-by-step mode OFF: searches animate automatically",0
msgSizeA      BYTE "Maze size set to ",0
msgSizeB      BYTE " - new maze generated (seed ",0
msgSizeC      BYTE ")",0
msgBadSize    BYTE "Choose 1, 2 or 3 - maze size unchanged",0
msgCancel     BYTE "Cancelled",0
msgPlayA      BYTE "PLAY: W/A/S/D (or arrows) move, Esc quits    Moves: ",0
msgPlayB      BYTE "    Shortest: ",0
msgWinA       BYTE "You reached the exit in ",0
msgWinB       BYTE " moves - the shortest path is ",0
msgWinC       BYTE " - perfect!",0
msgWinD       BYTE ".  Press any key.",0
msgPlayEnd    BYTE "Play mode ended",0
msgSaved      BYTE "Maze saved to ",0
msgLoadedA    BYTE "Loaded ",0
msgLoadedB    BYTE " (seed ",0
msgBye        BYTE "MazeForge32 closed.",0

.code

; ---------------------------------------------------------------------------
; GetKey: non-blocking keyboard read through the Win32 console input API.
; Irvine32's ReadKey calls FlushConsoleInputBuffer after every call, which
; discards keystrokes queued while the program is busy drawing; GetKey does
; not, so fast typing is never lost.
;   Returns ZF = 1 when no key is waiting.
;   Otherwise ZF = 0, EAX = ASCII code (0 for arrows etc.), EDX = virtual key.
; ---------------------------------------------------------------------------
GetKeyRaw PROC USES ebx ecx
    LOCAL rec:INPUT_RECORD, nEv:DWORD, hIn:DWORD
    INVOKE GetStdHandle, STD_INPUT_HANDLE
    mov  hIn, eax
gk_next:
    INVOKE PeekConsoleInput, hIn, ADDR rec, 1, ADDR nEv   ; is anything waiting?
    cmp  nEv, 0
    je   gk_none
    INVOKE ReadConsoleInput, hIn, ADDR rec, 1, ADDR nEv
    cmp  rec.EventType, KEY_EVENT
    jne  gk_next                        ; mouse / focus / resize events
    cmp  rec.Event.bKeyDown, 0
    je   gk_next                        ; key-release events
    movzx edx, rec.Event.wVirtualKeyCode
    cmp  edx, 10h                       ; Shift, Ctrl, Alt, Caps / Num / Scroll
    je   gk_next                        ; lock alone are not commands
    cmp  edx, 11h
    je   gk_next
    cmp  edx, 12h
    je   gk_next
    cmp  edx, 14h
    je   gk_next
    cmp  edx, 90h
    je   gk_next
    cmp  edx, 91h
    je   gk_next
    movzx eax, rec.Event.uChar.AsciiChar
    or   edx, edx                       ; EDX <> 0  ->  ZF = 0 (key available)
    ret
gk_none:
    xor  eax, eax                       ; ZF = 1
    ret
GetKeyRaw ENDP

; GetKey: GetKeyRaw run with the console in raw mode (no line buffering, no echo)
; and the previous mode restored afterwards.  EAX, EDX and ZF are kept.
GetKey PROC USES ebx
    LOCAL hIn:DWORD, saveFlags:DWORD
    INVOKE GetStdHandle, STD_INPUT_HANDLE
    mov  hIn, eax
    INVOKE GetConsoleMode, hIn, ADDR saveFlags
    INVOKE SetConsoleMode, hIn, 0
    call GetKeyRaw
    pushfd
    push eax
    push edx
    INVOKE SetConsoleMode, hIn, saveFlags
    pop  edx
    pop  eax
    popfd
    ret
GetKey ENDP

; SetInputMode: rawMode = 1 -> keys delivered at once, no echo (key loops);
;               rawMode = 0 -> normal line input with echo (typed prompts)
SetInputMode PROC USES eax, rawMode:DWORD
    LOCAL hIn:DWORD
    INVOKE GetStdHandle, STD_INPUT_HANDLE
    mov  hIn, eax
    xor  eax, eax
    cmp  rawMode, 0
    jne  sim_set
    mov  eax, 7                         ; processed + line input + echo
sim_set:
    INVOKE SetConsoleMode, hIn, eax
    ret
SetInputMode ENDP

; WaitKey: block until a key is pressed.  EAX = ASCII, EDX = virtual key code.
WaitKey PROC
wk_loop:
    mov  eax, 15
    call Delay                          ; do not spin the CPU while waiting
    call GetKey
    jz   wk_loop
    ret
WaitKey ENDP

; ---------------------------------------------------------------------------
; AnimStep: called by the solvers after every step.
;   Auto mode : pause AnimDelay ms, then look for Esc.
;   Step mode : wait until Space (go on) or Esc (stop) is pressed.
; Returns eax = 1 when the user wants to stop.  The time spent here is added to
; PausedMs so it is not counted as solving time.
; ---------------------------------------------------------------------------
AnimStep PROC USES ebx ecx edx
    LOCAL t0:DWORD
    call GetMseconds
    mov  t0, eax
    cmp  StepMode, 0
    jne  as_step

    mov  eax, AnimDelay                 ; ---- automatic animation
    test eax, eax
    jz   as_poll
    call Delay
as_poll:
    call GetKey
    jz   as_go
    cmp  eax, 1Bh                       ; Esc stops the search
    je   as_abort
    jmp  as_poll                        ; discard any other queued keys
as_go:
    xor  ebx, ebx
    jmp  as_done

as_step:                                ; ---- step-by-step: wait for the user
    mov  eax, 10
    call Delay
    call GetKey
    jz   as_step
    cmp  eax, 1Bh
    je   as_abort
    cmp  eax, ' '                       ; Space = one more step
    jne  as_step
    xor  ebx, ebx
    jmp  as_done
as_abort:
    mov  ebx, 1
as_done:
    call GetMseconds
    sub  eax, t0
    add  PausedMs, eax
    mov  eax, ebx
    ret
AnimStep ENDP

; ---------------------------------------------------------------------------
; Typed input.  AskLine reads a line on the prompt row, AskKey one key.
; ---------------------------------------------------------------------------
AskLine PROC USES ecx edx esi, pPrompt:PTR BYTE, pBuf:PTR BYTE, maxLen:DWORD
    INVOKE PromptBegin, pPrompt
    INVOKE SetCursorVisible, 1
    INVOKE SetInputMode, 0              ; line input with echo while typing
    mov  edx, pBuf
    mov  ecx, maxLen
    call ReadString                     ; eax = characters typed
    mov  esi, eax
    INVOKE SetInputMode, 1
    INVOKE SetCursorVisible, 0
    mov  eax, esi
    ret
AskLine ENDP

AskKey PROC USES edx, pPrompt:PTR BYTE  ; eax = key, letters folded to upper case
    INVOKE PromptBegin, pPrompt
    call WaitKey
    cmp  eax, 'a'
    jb   ak_done
    cmp  eax, 'z'
    ja   ak_done
    sub  eax, 20h
ak_done:
    ret
AskKey ENDP

; ParseSeed: strict conversion - digits only, value <= 2^32 - 1.
; Returns eax = value; CF = 1 when the text is not a valid number.
ParseSeed PROC USES ebx ecx edx esi, pBuf:PTR BYTE
    mov  esi, pBuf
    xor  eax, eax                       ; running value
ps_loop:
    movzx ebx, BYTE PTR [esi]
    test ebx, ebx
    jz   ps_ok
    sub  ebx, '0'
    cmp  ebx, 9
    ja   ps_bad                         ; unsigned: also catches chars below '0'
    mov  edx, 10
    mul  edx                            ; value * 10  (CF = 1 on overflow)
    jc   ps_bad
    add  eax, ebx
    jc   ps_bad
    inc  esi
    jmp  ps_loop
ps_ok:
    clc
    ret
ps_bad:
    xor  eax, eax
    stc
    ret
ParseSeed ENDP

; AskName: read a file name into NameBuf (Enter alone = maze.txt)
AskName PROC USES eax ecx esi edi
    INVOKE AskLine, ADDR promptName, ADDR NameBuf, 40
    test eax, eax
    jnz  an_done
    cld
    mov  esi, OFFSET DefaultName
    mov  edi, OFFSET NameBuf
    mov  ecx, LENGTHOF DefaultName
    rep  movsb
an_done:
    ret
AskName ENDP

; ---------------------------------------------------------------------------
; NewMaze: build a maze from a seed and show it (the caller clears the screen
; first when the size has changed)
; ---------------------------------------------------------------------------
NewMaze PROC, useSeed:DWORD
    INVOKE SetSeed, useSeed
    INVOKE ResetCounters                ; old results belong to the old maze
    INVOKE GenerateMaze
    INVOKE DrawScreen
    ret
NewMaze ENDP

; ---------------------------------------------------------------------------
; Menu handlers (no parameters; eax = 1 asks the main loop to quit)
; ---------------------------------------------------------------------------
DoGenerate PROC USES ebx edx
    INVOKE AskLine, ADDR promptSeed, ADDR LineBuf, 15
    test eax, eax
    jnz  dg_typed
    call GetMseconds                    ; Enter alone: clock-based random seed
    mov  ebx, eax
    jmp  dg_make
dg_typed:
    INVOKE ParseSeed, ADDR LineBuf
    jc   dg_bad
    mov  ebx, eax
dg_make:
    INVOKE NewMaze, ebx
    INVOKE MsgBegin, ATTR_OK
    mov  edx, OFFSET msgGenA
    call WriteString
    mov  eax, MazeSeed
    call WriteDec
    mov  edx, OFFSET msgGenB
    call WriteString
    mov  eax, GenMs
    call WriteDec
    mov  edx, OFFSET msgGenC
    call WriteString
    xor  eax, eax
    ret
dg_bad:
    INVOKE ShowMessage, ADDR msgBadSeed, ATTR_ERR
    xor  eax, eax
    ret
DoGenerate ENDP

; DoSolve: shared by BFS and DFS; animated, or step-by-step when StepMode = 1
DoSolve PROC USES ebx edx, algo:DWORD
    INVOKE ClearSolution                ; start from a clean maze
    INVOKE ResetRun
    INVOKE DrawMaze
    INVOKE DrawPanels
    cmp  StepMode, 0
    jne  dso_stepmsg
    INVOKE ShowMessage, ADDR msgRunning, ATTR_INFO
    jmp  dso_go
dso_stepmsg:
    INVOKE ShowMessage, ADDR msgStepHelp, ATTR_INFO
dso_go:
    INVOKE SolveMaze, algo, 1
    mov  ebx, eax
    cmp  ebx, SOLVE_ABORT
    je   dso_abort
    cmp  ebx, SOLVE_NONE
    je   dso_none
    INVOKE MsgBegin, ATTR_OK            ; ---- path found
    mov  edx, OFFSET msgBfsFound
    cmp  algo, ALGO_BFS
    je   dso_text
    mov  edx, OFFSET msgDfsFound
dso_text:
    call WriteString
    mov  eax, PathLen
    call WriteDec
    mov  edx, OFFSET msgSteps
    call WriteString
    mov  eax, VisitedCount
    call WriteDec
    mov  edx, OFFSET msgCells
    call WriteString
    mov  eax, SolveMs
    call WriteDec
    mov  edx, OFFSET msgMs
    call WriteString
    jmp  dso_done
dso_none:
    INVOKE ShowMessage, ADDR msgNoPath, ATTR_ERR
    jmp  dso_done
dso_abort:                              ; Esc: restore the maze
    INVOKE ClearSolution
    INVOKE ResetRun
    INVOKE DrawMaze
    INVOKE ShowMessage, ADDR msgStopped, ATTR_ERR
dso_done:
    INVOKE DrawPanels
    xor  eax, eax
    ret
DoSolve ENDP

DoSolveBFS PROC
    INVOKE DoSolve, ALGO_BFS
    ret
DoSolveBFS ENDP

DoSolveDFS PROC
    INVOKE DoSolve, ALGO_DFS
    ret
DoSolveDFS ENDP

; DoCompare: run both solvers on the same unchanged maze, then show the table
DoCompare PROC
    INVOKE ShowMessage, ADDR msgBoth, ATTR_INFO
    INVOKE SolveMaze, ALGO_DFS, 0       ; silent runs: pure search time
    INVOKE SolveMaze, ALGO_BFS, 0
    INVOKE ClearSolution                ; the maze itself is unchanged
    INVOKE ResetRun
    INVOKE ShowResults, 1
    call WaitKey
    INVOKE ClearScreen
    INVOKE DrawScreen
    INVOKE ShowMessage, ADDR msgCmpDone, ATTR_OK
    xor  eax, eax
    ret
DoCompare ENDP

DoViewStats PROC
    INVOKE ShowResults, 0
    call WaitKey
    INVOKE ClearScreen
    INVOKE DrawScreen
    INVOKE ShowMessage, ADDR msgStatsDone, ATTR_INFO
    xor  eax, eax
    ret
DoViewStats ENDP

DoStepToggle PROC
    xor  StepMode, 1
    INVOKE DrawAlgo
    cmp  StepMode, 0
    je   dst_off
    INVOKE ShowMessage, ADDR msgStepOn, ATTR_OK
    jmp  dst_done
dst_off:
    INVOKE ShowMessage, ADDR msgStepOff, ATTR_INFO
dst_done:
    xor  eax, eax
    ret
DoStepToggle ENDP

; DoChangeSize: choose a preset, then a new maze (same seed) is generated
DoChangeSize PROC USES ebx edx
    INVOKE AskKey, ADDR promptSize
    cmp  eax, 1Bh
    je   dcs_cancel
    sub  eax, '1'
    cmp  eax, NUM_SIZES - 1             ; unsigned: also rejects keys below '1'
    ja   dcs_bad
    INVOKE SetSize, eax
    INVOKE ClearScreen                  ; the old maze may be bigger
    INVOKE NewMaze, MazeSeed
    INVOKE MsgBegin, ATTR_OK
    mov  edx, OFFSET msgSizeA
    call WriteString
    mov  ebx, SizeIdx
    mov  edx, SizeNames[ebx*4]
    call WriteString
    mov  edx, OFFSET msgSizeB
    call WriteString
    mov  eax, MazeSeed
    call WriteDec
    mov  edx, OFFSET msgSizeC
    call WriteString
    xor  eax, eax
    ret
dcs_bad:
    INVOKE ShowMessage, ADDR msgBadSize, ATTR_ERR
    xor  eax, eax
    ret
dcs_cancel:
    INVOKE ShowMessage, ADDR msgCancel, ATTR_INFO
    xor  eax, eax
    ret
DoChangeSize ENDP

DoExit PROC
    mov  eax, 1
    ret
DoExit ENDP

; ---------------------------------------------------------------------------
; Optional feature: playable maze.  A marker (@) moves from S to E with W/A/S/D
; (or the arrow keys); the shortest possible number of moves (from a silent
; BFS) is shown so the player can try to match it.
; ---------------------------------------------------------------------------
PlayMsg PROC USES eax edx, moves:DWORD, par:DWORD
    INVOKE MsgBegin, ATTR_INFO
    mov  edx, OFFSET msgPlayA
    call WriteString
    mov  eax, moves
    call WriteDec
    mov  edx, OFFSET msgPlayB
    call WriteString
    mov  eax, par
    call WriteDec
    ret
PlayMsg ENDP

DoPlay PROC USES ebx esi edx
    LOCAL player:DWORD, moves:DWORD, par:DWORD, delta:DWORD
    INVOKE SolveMaze, ALGO_BFS, 0       ; par = length of the shortest path
    mov  eax, PathLen
    mov  par, eax
    INVOKE ClearSolution
    INVOKE ResetCounters
    INVOKE DrawMaze
    INVOKE DrawPanels
    mov  eax, StartIdx
    mov  player, eax
    mov  moves, 0
    INVOKE DrawPlayer, player
pl_loop:
    INVOKE PlayMsg, moves, par
pl_key:
    call WaitKey                        ; eax = ASCII, edx = virtual key
    cmp  eax, 1Bh
    je   pl_quit
    cmp  eax, 'a'
    jb   pl_upper
    cmp  eax, 'z'
    ja   pl_upper
    sub  eax, 20h
pl_upper:
    mov  ebx, MazeCols
    cmp  eax, 'W'
    je   pl_up
    cmp  eax, 'S'
    je   pl_down
    cmp  eax, 'A'
    je   pl_left
    cmp  eax, 'D'
    je   pl_right
    test eax, eax
    jnz  pl_key                         ; some other character: ignore
    cmp  edx, MF_VK_UP
    je   pl_up
    cmp  edx, MF_VK_DOWN
    je   pl_down
    cmp  edx, MF_VK_LEFT
    je   pl_left
    cmp  edx, MF_VK_RIGHT
    je   pl_right
    jmp  pl_key
pl_up:
    neg  ebx
    mov  delta, ebx
    jmp  pl_move
pl_down:
    mov  delta, ebx
    jmp  pl_move
pl_left:
    mov  delta, -1
    jmp  pl_move
pl_right:
    mov  delta, 1
pl_move:
    mov  esi, player
    add  esi, delta
    cmp  Grid[esi], C_WALL              ; walls block the move
    je   pl_key
    INVOKE DrawCellAt, player           ; restore the cell we leave
    mov  player, esi
    inc  moves
    INVOKE DrawPlayer, player
    cmp  esi, ExitIdx
    jne  pl_loop

    INVOKE MsgBegin, ATTR_OK            ; ---- reached the exit
    mov  edx, OFFSET msgWinA
    call WriteString
    mov  eax, moves
    call WriteDec
    mov  edx, OFFSET msgWinB
    call WriteString
    mov  eax, par
    call WriteDec
    mov  eax, moves
    cmp  eax, par
    jne  pl_win_end
    mov  edx, OFFSET msgWinC
    call WriteString
pl_win_end:
    mov  edx, OFFSET msgWinD
    call WriteString
    call WaitKey
pl_quit:
    INVOKE DrawCellAt, player
    INVOKE ShowMessage, ADDR msgPlayEnd, ATTR_INFO
    xor  eax, eax
    ret
DoPlay ENDP

; ---------------------------------------------------------------------------
; Optional feature: save / load as a plain text file
; ---------------------------------------------------------------------------
DoSaveLoad PROC USES edx
    INVOKE AskKey, ADDR promptSL
    cmp  eax, 'S'
    je   dsl_save
    cmp  eax, 'L'
    je   dsl_load
    INVOKE ShowMessage, ADDR msgCancel, ATTR_INFO
    xor  eax, eax
    ret

dsl_save:
    INVOKE AskName
    INVOKE SaveMaze, ADDR NameBuf
    test eax, eax
    jnz  dsl_err
    INVOKE MsgBegin, ATTR_OK
    mov  edx, OFFSET msgSaved
    call WriteString
    mov  edx, OFFSET NameBuf
    call WriteString
    xor  eax, eax
    ret

dsl_load:
    INVOKE AskName
    INVOKE LoadMaze, ADDR NameBuf       ; the current maze is kept on any error
    test eax, eax
    jnz  dsl_err
    INVOKE ResetCounters
    INVOKE ClearScreen                  ; the size may have changed
    INVOKE DrawScreen
    INVOKE MsgBegin, ATTR_OK
    mov  edx, OFFSET msgLoadedA
    call WriteString
    mov  edx, OFFSET NameBuf
    call WriteString
    mov  edx, OFFSET msgLoadedB
    call WriteString
    mov  eax, MazeSeed
    call WriteDec
    mov  edx, OFFSET msgSizeC
    call WriteString
    xor  eax, eax
    ret

dsl_err:
    INVOKE ShowFileError, eax
    xor  eax, eax
    ret
DoSaveLoad ENDP

; ---------------------------------------------------------------------------
; Dispatch: look the key up in KeyTable, then call its handler through the
; jump table.  Any other key is rejected with a message.  Returns eax = 1 to quit.
; ---------------------------------------------------------------------------
Dispatch PROC USES ebx ecx edi, keyCh:DWORD
    mov  eax, keyCh
    cld
    mov  edi, OFFSET KeyTable
    mov  ecx, KEYCOUNT
    repne scasb                         ; compares AL with each table byte
    jne  dp_invalid
    sub  edi, OFFSET KeyTable + 1       ; index of the matching entry
    call KeyHandlers[edi*4]             ; jump table
    ret
dp_invalid:
    INVOKE ShowMessage, ADDR msgInvalid, ATTR_ERR
    xor  eax, eax
    ret
Dispatch ENDP

; ---------------------------------------------------------------------------
; main
; ---------------------------------------------------------------------------
main PROC C
    INVOKE SetCursorVisible, 0
    INVOKE SetInputMode, 1              ; raw keys for the menu loop
    INVOKE SetSize, 1                   ; Medium by default
    INVOKE ClearScreen
    call GetMseconds                    ; first maze: clock-based seed
    INVOKE NewMaze, eax
    INVOKE ShowMessage, ADDR msgWelcome, ATTR_INFO

main_loop:
    INVOKE DrawPrompt                   ; "Enter your choice: _"
    call WaitKey
    mov  ebx, eax
    cmp  ebx, 32                        ; echo printable keys only
    jb   main_dispatch
    cmp  ebx, 126
    ja   main_dispatch
    INVOKE EchoKey, ebx
main_dispatch:
    INVOKE Dispatch, ebx
    cmp  eax, 1
    jne  main_loop

    INVOKE ClearScreen                  ; ---- shutdown
    INVOKE ShowMessage, ADDR msgBye, ATTR_OK
    mov  eax, ATTR_OPEN
    call SetTextColor
    mov  dh, ROW_MSG + 1
    mov  dl, 0
    call Gotoxy
    INVOKE SetCursorVisible, 1
    INVOKE SetInputMode, 0              ; hand the console back in normal mode
    exit
main ENDP

END main
