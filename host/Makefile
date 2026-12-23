# Host shim build: test binary, shared libGL, and scene generator.

CC ?= cc
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Werror -Wno-unused-parameter
LDLIBS ?= -lm

UNAME_S := $(shell uname -s)

GLX_SRC =
GLX_LIB =
ifeq ($(UNAME_S),Linux)
GLX_SRC = libgpu1/gl/glx_stub.c
GLX_LIB = -lX11
endif

SRC = libgpu1/gl/gpu_cmd.c libgpu1/gl/gl_state.c libgpu1/gl/gl_imm.c libgpu1/gl/gl_entry.c libgpu1/gl/gl_tex.c libgpu1/gl/gl_array.c $(GLX_SRC)
CORE_SRC = libgpu1/gl/gpu_cmd.c libgpu1/gl/gl_state.c libgpu1/gl/gl_imm.c libgpu1/gl/gl_entry.c libgpu1/gl/gl_tex.c libgpu1/gl/gl_array.c
HDR = libgpu1/gpu_regs.h libgpu1/gl/gpu_gl.h libgpu1/gl/gpu_gl_api.h libgpu1/gl/gpu_gl_types.h libgpu1/gl/gpu_glx.h

all: build/test_shim build/libGL.so.1

build/mkscene: tools/mkscene.c $(CORE_SRC) $(HDR)
	mkdir -p build
	$(CC) $(CFLAGS) -Ilibgpu1 -o $@ tools/mkscene.c $(CORE_SRC) $(LDLIBS)

scene: build/mkscene
	./build/mkscene build/scene.bin

build/test_shim: tests/test_shim.c $(SRC) $(HDR)
	mkdir -p build
	$(CC) $(CFLAGS) -Ilibgpu1 -o $@ tests/test_shim.c $(SRC) $(LDLIBS) $(GLX_LIB)

build/libGL.so.1: $(SRC) $(HDR)
	mkdir -p build
	$(CC) $(CFLAGS) -fPIC -shared -o $@ $(SRC) $(LDLIBS) $(GLX_LIB)

test: build/test_shim
	./build/test_shim

clean:
	rm -rf build

.PHONY: all scene test clean
