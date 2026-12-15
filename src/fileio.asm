; =============================================================================
; fileio.asm - OPTIONAL feature: save / load a maze as a plain text file
;
; The file can be opened and checked in any text editor:
;
;     MAZEFORGE32
;     SEED 12345
;     ROWS 11
;     COLS 21
;     #####################
;     #S..#...............#      '#' wall   '.' open   'S' start   'E' exit
;     ...
;
; A loaded file is read into a buffer and completely validated (header, preset
; size, row lengths, characters, solid border, S and E in their fixed places)
; into a temporary grid.  The current maze is replaced only when every check
; passes, so a bad file can never corrupt the program state.
; Irvine32 procedures used: CreateOutputFile, WriteToFile, OpenInputFile,
; ReadFromFile, CloseFile.
; =============================================================================
INCLUDE mazeforge.inc

EXTERNDEF GenMs:DWORD
EXTERNDEF GenMaxDepth:DWORD

.data
FileBuf     BYTE FILE_BUFSZ DUP(0)
TempGrid    BYTE MAX_CELLS DUP(0)       ; loaded maze, validated before it is used
FileEnd     DWORD 0                     ; first byte after the loaded text

hdrText     BYTE "MAZEFORGE32",0
seedText    BYTE "SEED ",0
rowsText    BYTE "ROWS ",0
colsText    BYTE "COLS ",0
eolText        BYTE 13,10,0
GlyphTable  BYTE '#', '.', 'S', 'E', '.', '.'   ; cell code -> file character

eOk         BYTE "OK",0
eOpen       BYTE "Cannot open that file - current maze kept",0
eEmpty      BYTE "The file is empty - current maze kept",0
eHeader     BYTE "Not a MazeForge32 file (bad header) - current maze kept",0
eSize       BYTE "Maze size not supported (use 9x15, 11x21 or 15x25) - current maze kept",0
eRows       BYTE "Maze rows are missing or have the wrong length - current maze kept",0
eCells      BYTE "Invalid maze (bad character, border, Start or Exit) - current maze kept",0
eIo         BYTE "File input/output error - current maze kept",0
ErrTable    DWORD OFFSET eOk, OFFSET eOpen, OFFSET eEmpty, OFFSET eHeader
            DWORD OFFSET eSize, OFFSET eRows, OFFSET eCells, OFFSET eIo

.code

; ---------------------------------------------------------------------------
; Text builders (register convention):  ESI = source, EDI = destination
; ---------------------------------------------------------------------------
PutText PROC                            ; copy a zero-terminated string, no terminator
pt_loop:
    lodsb
    test al, al
    jz   pt_done
    stosb
    jmp  pt_loop
pt_done:
    ret
PutText ENDP

PutNumber PROC USES eax ebx ecx edx     ; EAX = value, written in decimal at EDI
    mov  ebx, 10
    xor  ecx, ecx                       ; digit count
pn_div:
    xor  edx, edx
    div  ebx                            ; remainder = next digit (last first)
    push edx                            ; the hardware stack reverses the order
    inc  ecx
    test eax, eax
    jnz  pn_div
pn_out:
    pop  eax
    add  al, '0'
    stosb
    loop pn_out
    ret
PutNumber ENDP

; ---------------------------------------------------------------------------
; SaveMaze: returns eax = ERR_OK or ERR_IO
; ---------------------------------------------------------------------------
SaveMaze PROC USES ebx ecx edx esi edi, pName:PTR BYTE
    LOCAL nBytes:DWORD
    cld
    mov  edi, OFFSET FileBuf
    mov  esi, OFFSET hdrText
    call PutText
    mov  esi, OFFSET eolText
    call PutText
    mov  esi, OFFSET seedText
    call PutText
    mov  eax, MazeSeed
    call PutNumber
    mov  esi, OFFSET eolText
    call PutText
    mov  esi, OFFSET rowsText
    call PutText
    mov  eax, MazeRows
    call PutNumber
    mov  esi, OFFSET eolText
    call PutText
    mov  esi, OFFSET colsText
    call PutText
    mov  eax, MazeCols
    call PutNumber
    mov  esi, OFFSET eolText
    call PutText

    xor  ebx, ebx                       ; cell index
    mov  ecx, MazeRows
sv_row:
    push ecx                            ; remember the row counter
    mov  ecx, MazeCols
sv_col:
    movzx eax, Grid[ebx]
    mov  al, GlyphTable[eax]            ; explored / path cells are saved as open
    stosb
    inc  ebx
    loop sv_col
    mov  esi, OFFSET eolText
    call PutText
    pop  ecx
    loop sv_row

    mov  eax, edi                       ; size = end pointer - start pointer
    sub  eax, OFFSET FileBuf
    mov  nBytes, eax
    mov  edx, pName
    call CreateOutputFile
    cmp  eax, INVALID_HANDLE_VALUE
    je   sm_fail
    mov  ebx, eax                       ; file handle
    mov  edx, OFFSET FileBuf
    mov  ecx, nBytes
    call WriteToFile                    ; eax = bytes written
    mov  esi, eax
    mov  eax, ebx
    call CloseFile
    cmp  esi, nBytes
    jne  sm_fail
    mov  eax, ERR_OK
    ret
sm_fail:
    mov  eax, ERR_IO
    ret
SaveMaze ENDP

; ---------------------------------------------------------------------------
; Text readers (register convention):  ESI = file pointer, CF = 1 on error
; ---------------------------------------------------------------------------
Expect PROC USES eax                    ; EDI -> expected text, must match at ESI
ex_loop:
    mov  al, [edi]
    test al, al
    jz   ex_ok
    cmp  esi, FileEnd
    jae  ex_bad
    cmp  al, [esi]
    jne  ex_bad
    inc  esi
    inc  edi
    jmp  ex_loop
ex_ok:
    clc
    ret
ex_bad:
    stc
    ret
Expect ENDP

ReadNum PROC USES ebx ecx edx           ; EAX = decimal number at ESI
    xor  eax, eax
    xor  ecx, ecx                       ; number of digits
rn_loop:
    cmp  esi, FileEnd
    jae  rn_end
    movzx ebx, BYTE PTR [esi]
    sub  ebx, '0'
    cmp  ebx, 9
    ja   rn_end                         ; not a digit
    mov  edx, 10
    mul  edx                            ; CF = 1 on overflow
    jc   rn_bad
    add  eax, ebx
    jc   rn_bad
    inc  esi
    inc  ecx
    jmp  rn_loop
rn_end:
    test ecx, ecx
    jz   rn_bad                         ; no digits at all
    clc
    ret
rn_bad:
    stc
    ret
ReadNum ENDP

SkipEol PROC                            ; accepts CR LF or a bare LF
    cmp  esi, FileEnd
    jae  se_bad
    cmp  BYTE PTR [esi], 13
    jne  se_lf
    inc  esi
    cmp  esi, FileEnd
    jae  se_bad
se_lf:
    cmp  BYTE PTR [esi], 10
    jne  se_bad
    inc  esi
    clc
    ret
se_bad:
    stc
    ret
SkipEol ENDP

; ---------------------------------------------------------------------------
; LoadMaze: returns eax = ERR_OK, or the reason the file was rejected.
; On any error the current maze is left untouched.
; ---------------------------------------------------------------------------
LoadMaze PROC USES ebx ecx edx esi edi, pName:PTR BYTE
    LOCAL nRead:DWORD, newRows:DWORD, newCols:DWORD, newSeed:DWORD
    LOCAL newIdx:DWORD, rowNo:DWORD

    cld
    mov  edi, OFFSET FileBuf            ; stale bytes must not look like file content
    mov  ecx, FILE_BUFSZ
    xor  al, al
    rep  stosb

    mov  edx, pName
    call OpenInputFile
    cmp  eax, INVALID_HANDLE_VALUE
    je   lm_open
    mov  ebx, eax                       ; file handle
    mov  edx, OFFSET FileBuf
    mov  ecx, FILE_BUFSZ
    call ReadFromFile                   ; CF = 1 on error
    pushfd                              ; keep CF across CloseFile
    mov  nRead, eax
    mov  eax, ebx
    call CloseFile
    popfd
    jc   lm_io
    cmp  nRead, 0
    je   lm_empty
    mov  eax, OFFSET FileBuf
    add  eax, nRead
    mov  FileEnd, eax

    ; ---- header: MAZEFORGE32 / SEED n / ROWS n / COLS n
    mov  esi, OFFSET FileBuf
    mov  edi, OFFSET hdrText
    call Expect
    jc   lm_header
    call SkipEol
    jc   lm_header
    mov  edi, OFFSET seedText
    call Expect
    jc   lm_header
    call ReadNum
    jc   lm_header
    mov  newSeed, eax
    call SkipEol
    jc   lm_header
    mov  edi, OFFSET rowsText
    call Expect
    jc   lm_header
    call ReadNum
    jc   lm_header
    mov  newRows, eax
    call SkipEol
    jc   lm_header
    mov  edi, OFFSET colsText
    call Expect
    jc   lm_header
    call ReadNum
    jc   lm_header
    mov  newCols, eax
    call SkipEol
    jc   lm_header

    ; ---- the size must be one of the three presets
    xor  ebx, ebx
lm_find:
    mov  eax, SizeRows[ebx*4]
    cmp  eax, newRows
    jne  lm_find_next
    mov  eax, SizeCols[ebx*4]
    cmp  eax, newCols
    je   lm_found
lm_find_next:
    inc  ebx
    cmp  ebx, NUM_SIZES
    jb   lm_find
    jmp  lm_size
lm_found:
    mov  newIdx, ebx

    ; ---- maze rows -> TempGrid (validated while reading)
    mov  edi, OFFSET TempGrid
    mov  rowNo, 0
lm_row:
    xor  ecx, ecx                       ; column
lm_col:
    cmp  esi, FileEnd
    jae  lm_rows
    mov  al, [esi]
    cmp  al, 13                         ; a line break before the row is complete
    je   lm_rows                        ; means the row is too short
    cmp  al, 10
    je   lm_rows
    cmp  al, '#'
    je   lm_wall
    cmp  al, '.'
    je   lm_open_cell
    cmp  al, 'S'
    je   lm_start
    cmp  al, 'E'
    je   lm_exit
    jmp  lm_cells                       ; any other character is invalid
lm_wall:
    mov  bl, C_WALL
    jmp  lm_store
lm_open_cell:
    mov  bl, C_OPEN                     ; the border must be solid wall
    cmp  rowNo, 0
    je   lm_cells
    mov  eax, newRows
    dec  eax
    cmp  rowNo, eax
    je   lm_cells
    test ecx, ecx
    jz   lm_cells
    mov  eax, newCols
    dec  eax
    cmp  ecx, eax
    je   lm_cells
    jmp  lm_store
lm_start:
    mov  bl, C_START                    ; S only at (1,1)
    cmp  rowNo, 1
    jne  lm_cells
    cmp  ecx, 1
    jne  lm_cells
    jmp  lm_store
lm_exit:
    mov  bl, C_EXIT                     ; E only at (rows-2, cols-2)
    mov  eax, newRows
    sub  eax, 2
    cmp  rowNo, eax
    jne  lm_cells
    mov  eax, newCols
    sub  eax, 2
    cmp  ecx, eax
    jne  lm_cells
lm_store:
    mov  [edi], bl
    inc  edi
    inc  esi
    inc  ecx
    cmp  ecx, newCols
    jb   lm_col                         ; next column
    inc  rowNo
    mov  eax, rowNo
    cmp  eax, newRows
    jae  lm_last
    call SkipEol                        ; line break between rows
    jc   lm_rows
    jmp  lm_row
lm_last:
    cmp  esi, FileEnd                   ; the last row may end the file
    jae  lm_check
    call SkipEol
    jc   lm_rows
    cmp  esi, FileEnd                   ; nothing may follow the last row
    jb   lm_rows

    ; ---- S and E must really be present
lm_check:
    mov  eax, newCols
    inc  eax
    cmp  TempGrid[eax], C_START
    jne  lm_cells
    mov  eax, newRows
    sub  eax, 2
    mul  newCols
    add  eax, newCols
    sub  eax, 2
    cmp  TempGrid[eax], C_EXIT
    jne  lm_cells

    ; ---- everything is valid: replace the current maze
    INVOKE SetSize, newIdx
    cld
    mov  esi, OFFSET TempGrid
    mov  edi, OFFSET Grid
    mov  ecx, MAX_CELLS
    rep  movsb
    INVOKE ClearSolution                ; visited marks and parents reset
    INVOKE SetSeed, newSeed
    mov  GenMs, 0
    mov  GenMaxDepth, 0
    mov  eax, ERR_OK
    ret

lm_open:   mov eax, ERR_OPEN
           ret
lm_io:     mov eax, ERR_IO
           ret
lm_empty:  mov eax, ERR_EMPTY
           ret
lm_header: mov eax, ERR_HEADER
           ret
lm_size:   mov eax, ERR_SIZE
           ret
lm_rows:   mov eax, ERR_ROWS
           ret
lm_cells:  mov eax, ERR_CELLS
           ret
LoadMaze ENDP

; ---------------------------------------------------------------------------
; ShowFileError: message looked up in ErrTable
; ---------------------------------------------------------------------------
ShowFileError PROC USES eax ebx, errCode:DWORD
    mov  ebx, errCode
    cmp  ebx, ERR_IO
    jbe  sfe_ok
    mov  ebx, ERR_IO
sfe_ok:
    mov  eax, ErrTable[ebx*4]
    INVOKE ShowMessage, eax, ATTR_ERR
    ret
ShowFileError ENDP

END
