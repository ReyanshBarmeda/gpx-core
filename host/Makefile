# Host shim build: test binary, shared libGL, and scene generator.

CC ?= cc
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-parameter
LDLIBS ?= -lm

UNAME_S := $(shell uname -s)

GLX_SRC =
GLX_LIB =
ifeq ($(UNAME_S),Linux)
GLX_SRC = libgpx/gl/glx_stub.c
GLX_LIB = -lX11
endif

SRC = libgpx/gl/gpu_cmd.c libgpx/gl/gl_state.c libgpx/gl/gl_imm.c libgpx/gl/gl_entry.c libgpx/gl/gl_tex.c libgpx/gl/gl_array.c $(GLX_SRC)
CORE_SRC = libgpx/gl/gpu_cmd.c libgpx/gl/gl_state.c libgpx/gl/gl_imm.c libgpx/gl/gl_entry.c libgpx/gl/gl_tex.c libgpx/gl/gl_array.c
HDR = libgpx/gpu_regs.h libgpx/gl/gpu_gl.h libgpx/gl/gpu_gl_api.h libgpx/gl/gpu_gl_types.h libgpx/gl/gpu_glx.h

all: build/test_shim build/libGL.so.1

build/mkscene: tools/mkscene.c $(CORE_SRC) $(HDR)
	mkdir -p build
	$(CC) $(CFLAGS) -Ilibgpx -o $@ tools/mkscene.c $(CORE_SRC) $(LDLIBS)

scene: build/mkscene
	./build/mkscene build/scene.bin

build/test_shim: tests/test_shim.c $(SRC) $(HDR)
	mkdir -p build
	$(CC) $(CFLAGS) -Ilibgpx -o $@ tests/test_shim.c $(SRC) $(LDLIBS) $(GLX_LIB)

build/libGL.so.1: $(SRC) $(HDR)
	mkdir -p build
	$(CC) $(CFLAGS) -fPIC -shared -o $@ $(SRC) $(LDLIBS) $(GLX_LIB)

test: build/test_shim
	./build/test_shim

clean:
	rm -rf build

.PHONY: all scene test clean
