CC ?= gcc
RAYLIB_CFLAGS ?= -I/usr/local/include
RAYLIB_LIBS ?= -L/usr/local/lib -lraylib -lGL -lm -lpthread -ldl -lrt -lX11

SRC := $(wildcard src/*.c)
OBJ := $(patsubst src/%.c,build/%.o,$(SRC))
TARGET := build/magnetar_game

.PHONY: all clean run smoke tools

all: $(TARGET)

$(TARGET): $(OBJ)
	@mkdir -p build
	$(CC) $(OBJ) $(RAYLIB_LIBS) -o $@
	@echo "Built $(TARGET)"

build/%.o: src/%.c src/game.h | build
	$(CC) $(CFLAGS) $(RAYLIB_CFLAGS) -Isrc -c $< -o $@

build:
	@mkdir -p build

run: $(TARGET)
	@cd .. && ./game/build/magnetar_game

smoke: $(TARGET)
	@mkdir -p build
	@cd .. && xvfb-run -a ./game/build/magnetar_game --smoke 4 --no-audio --screenshot game/build/smoke.png

tools:
	@echo "Map assets are generated with tools/fbx2obj.c and tools/downscale_images.py"

clean:
	rm -rf build
