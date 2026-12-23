// GLX stub entry points used when libGL is built as libGL.so.1.

#ifndef GPU_GLX_H
#define GPU_GLX_H

#include "gpu_gl_types.h"

#ifdef __linux__

#include <X11/Xlib.h>
#include <X11/Xutil.h>

typedef XID GLXDrawable;
typedef struct __GLXcontextRec *GLXContext;
typedef struct __GLXFBConfigRec *GLXFBConfig;

#define GLX_USE_GL 1
#define GLX_BUFFER_SIZE 2
#define GLX_LEVEL 3
#define GLX_RGBA 4
#define GLX_DOUBLEBUFFER 5
#define GLX_STEREO 6
#define GLX_AUX_BUFFERS 7
#define GLX_RED_SIZE 8
#define GLX_GREEN_SIZE 9
#define GLX_BLUE_SIZE 10
#define GLX_ALPHA_SIZE 11
#define GLX_DEPTH_SIZE 12
#define GLX_STENCIL_SIZE 13
#define GLX_ACCUM_RED_SIZE 14
#define GLX_ACCUM_GREEN_SIZE 15
#define GLX_ACCUM_BLUE_SIZE 16
#define GLX_ACCUM_ALPHA_SIZE 17
#define GLX_VENDOR 1
#define GLX_VERSION 2
#define GLX_EXTENSIONS 3
#define GLX_VISUAL_ID 0x800B
#define GLX_CONFIG_CAVEAT 0x20
#define GLX_X_VISUAL_TYPE 0x22
#define GLX_DRAWABLE_TYPE 0x8010
#define GLX_RENDER_TYPE 0x8011
#define GLX_X_RENDERABLE 0x8012
#define GLX_FBCONFIG_ID 0x8013
#define GLX_WINDOW_BIT 0x00000001
#define GLX_RGBA_BIT 0x00000001
#define GLX_TRUE_COLOR 0x8002
#define GLX_SAMPLE_BUFFERS 100000
#define GLX_SAMPLES 100001
#define GLX_DONT_CARE 0xFFFFFFFF
#define GLX_BAD_ATTRIBUTE 2

XVisualInfo *glXChooseVisual(Display *dpy, int screen, int *attribList);
GLXContext glXCreateContext(Display *dpy, XVisualInfo *vis, GLXContext share, Bool direct);
void glXDestroyContext(Display *dpy, GLXContext ctx);
Bool glXMakeCurrent(Display *dpy, GLXDrawable drawable, GLXContext ctx);
void glXSwapBuffers(Display *dpy, GLXDrawable drawable);
Bool glXQueryExtension(Display *dpy, int *errorBase, int *eventBase);
Bool glXQueryVersion(Display *dpy, int *major, int *minor);
const char *glXQueryExtensionsString(Display *dpy, int screen);
const char *glXGetClientString(Display *dpy, int name);
int glXGetConfig(Display *dpy, XVisualInfo *vis, int attrib, int *value);
GLXFBConfig *glXChooseFBConfig(Display *dpy, int screen, const int *attribList, int *nitems);
XVisualInfo *glXGetVisualFromFBConfig(Display *dpy, GLXFBConfig config);
GLXContext glXCreateNewContext(Display *dpy, GLXFBConfig config, int renderType,
                               GLXContext share, Bool direct);
Bool glXMakeContextCurrent(Display *dpy, GLXDrawable draw, GLXDrawable read, GLXContext ctx);
int glXGetFBConfigAttrib(Display *dpy, GLXFBConfig config, int attribute, int *value);
void glXWaitGL(void);
void glXWaitX(void);
void glXCopyContext(Display *dpy, GLXContext src, GLXContext dst, unsigned long mask);
void *glXGetProcAddress(const GLubyte *name);
void *glXGetProcAddressARB(const GLubyte *name);

#endif

#endif
