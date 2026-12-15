# MazeForge32 - Linux/macOS cross-build (UASM + MinGW-w64) for testing under Wine.
# On Windows use build.bat (MASM ml.exe) or the Visual Studio project instead.
#
#   make IRVINE=/path/to/Irvine      (directory holding Irvine32.inc / Irvine32.lib)
#   make run                         (runs the .exe under Wine inside a pty)
IRVINE ?= /tmp/Irvine32
UASM   ?= uasm
MINGW  ?= i686-w64-mingw32-gcc
SRC     = src
OBJ     = build
MODULES = main grid generate solve draw fileio
OBJS    = $(addprefix $(OBJ)/,$(addsuffix .o,$(MODULES)))

all: $(OBJ)/MazeForge32.exe

$(OBJ)/%.o: $(SRC)/%.asm $(SRC)/mazeforge.inc | $(OBJ)
	$(UASM) -coff -nologo -I$(SRC) -I$(IRVINE) -Fo$@ $<

$(OBJ)/MazeForge32.exe: $(OBJS)
	$(MINGW) -nostartfiles -Wl,-e,_main -o $@ $(OBJS) $(IRVINE)/Irvine32.lib -lkernel32 -luser32

$(OBJ):
	mkdir -p $(OBJ)

run: all
	script -qec "wine $(OBJ)/MazeForge32.exe" /dev/null

clean:
	rm -rf $(OBJ)

.PHONY: all run clean
