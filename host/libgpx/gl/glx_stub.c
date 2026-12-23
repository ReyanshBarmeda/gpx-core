// Minimal GLX 1.4 API and glXGetProcAddress table so the desktop
// loader and Xash3D FWGS can resolve GL entry points against libGL.

#include "gpu_glx.h"

#ifdef __linux__

#include "gpu_gl.h"

#include <stdlib.h>
#include <string.h>

struct __GLXcontextRec {
  int active;
};

struct __GLXFBConfigRec {
  int id;
};

static struct __GLXcontextRec the_context;
static struct __GLXFBConfigRec the_config;
static GLXContext current_context;

static XVisualInfo *make_visual(Display *dpy, int screen)
{
  XVisualInfo *vi;
  Visual *vis;
  int s = screen;
  if (dpy == NULL) {
    return NULL;
  }
  if (s < 0) {
    s = DefaultScreen(dpy);
  }
  vi = (XVisualInfo *)calloc(1, sizeof(*vi));
  if (vi == NULL) {
    return NULL;
  }
  vis = DefaultVisual(dpy, s);
  vi->visual = vis;
  vi->visualid = XVisualIDFromVisual(vis);
  vi->screen = s;
  vi->depth = DefaultDepth(dpy, s);
  vi->class = TrueColor;
  vi->red_mask = vis->red_mask;
  vi->green_mask = vis->green_mask;
  vi->blue_mask = vis->blue_mask;
  vi->colormap_size = vis->map_entries;
  vi->bits_per_rgb = vis->bits_per_rgb;
  return vi;
}

XVisualInfo *glXChooseVisual(Display *dpy, int screen, int *attribList)
{
  (void)attribList;
  return make_visual(dpy, screen);
}

GLXContext glXCreateContext(Display *dpy, XVisualInfo *vis, GLXContext share, Bool direct)
{
  (void)dpy;
  (void)vis;
  (void)share;
  (void)direct;
  return &the_context;
}

void glXDestroyContext(Display *dpy, GLXContext ctx)
{
  (void)dpy;
  if (ctx == current_context) {
    current_context = NULL;
  }
}

Bool glXMakeCurrent(Display *dpy, GLXDrawable drawable, GLXContext ctx)
{
  (void)dpy;
  (void)drawable;
  current_context = ctx;
  return True;
}

void glXSwapBuffers(Display *dpy, GLXDrawable drawable)
{
  (void)dpy;
  (void)drawable;
  gpx_present();
}

Bool glXQueryExtension(Display *dpy, int *errorBase, int *eventBase)
{
  (void)dpy;
  if (errorBase != NULL) {
    *errorBase = 0;
  }
  if (eventBase != NULL) {
    *eventBase = 0;
  }
  return True;
}

Bool glXQueryVersion(Display *dpy, int *major, int *minor)
{
  (void)dpy;
  if (major != NULL) {
    *major = 1;
  }
  if (minor != NULL) {
    *minor = 4;
  }
  return True;
}

const char *glXQueryExtensionsString(Display *dpy, int screen)
{
  (void)dpy;
  (void)screen;
  return "";
}

const char *glXGetClientString(Display *dpy, int name)
{
  (void)dpy;
  switch (name) {
  case GLX_VENDOR:
    return "gpx-core";
  case GLX_VERSION:
    return "1.4";
  case GLX_EXTENSIONS:
    return "";
  default:
    return "";
  }
}

static unsigned long default_visual_id(Display *dpy)
{
  int s;
  if (dpy == NULL) {
    return 0;
  }
  s = DefaultScreen(dpy);
  return XVisualIDFromVisual(DefaultVisual(dpy, s));
}

static int config_value(Display *dpy, int attribute, int *value)
{
  switch (attribute) {
  case GLX_USE_GL:
  case GLX_RGBA:
  case GLX_DOUBLEBUFFER:
  case GLX_X_RENDERABLE:
    *value = True;
    break;
  case GLX_BUFFER_SIZE:
    *value = 32;
    break;
  case GLX_LEVEL:
  case GLX_STEREO:
  case GLX_AUX_BUFFERS:
  case GLX_ACCUM_RED_SIZE:
  case GLX_ACCUM_GREEN_SIZE:
  case GLX_ACCUM_BLUE_SIZE:
  case GLX_ACCUM_ALPHA_SIZE:
  case GLX_SAMPLE_BUFFERS:
  case GLX_SAMPLES:
  case GLX_CONFIG_CAVEAT:
    *value = 0;
    break;
  case GLX_RED_SIZE:
  case GLX_GREEN_SIZE:
  case GLX_BLUE_SIZE:
  case GLX_ALPHA_SIZE:
    *value = 8;
    break;
  case GLX_DEPTH_SIZE:
    *value = 24;
    break;
  case GLX_STENCIL_SIZE:
    *value = 8;
    break;
  case GLX_VISUAL_ID:
    *value = (int)default_visual_id(dpy);
    break;
  case GLX_FBCONFIG_ID:
    *value = the_config.id;
    break;
  case GLX_DRAWABLE_TYPE:
    *value = GLX_WINDOW_BIT;
    break;
  case GLX_RENDER_TYPE:
    *value = GLX_RGBA_BIT;
    break;
  case GLX_X_VISUAL_TYPE:
    *value = GLX_TRUE_COLOR;
    break;
  default:
    *value = 0;
    return GLX_BAD_ATTRIBUTE;
  }
  return 0;
}

int glXGetConfig(Display *dpy, XVisualInfo *vis, int attrib, int *value)
{
  (void)vis;
  if (value == NULL) {
    return GLX_BAD_ATTRIBUTE;
  }
  return config_value(dpy, attrib, value);
}

GLXFBConfig *glXChooseFBConfig(Display *dpy, int screen, const int *attribList, int *nitems)
{
  GLXFBConfig *arr;
  (void)dpy;
  (void)screen;
  (void)attribList;
  arr = (GLXFBConfig *)calloc(1, sizeof(GLXFBConfig));
  if (arr == NULL) {
    if (nitems != NULL) {
      *nitems = 0;
    }
    return NULL;
  }
  the_config.id = 1;
  arr[0] = &the_config;
  if (nitems != NULL) {
    *nitems = 1;
  }
  return arr;
}

XVisualInfo *glXGetVisualFromFBConfig(Display *dpy, GLXFBConfig config)
{
  (void)config;
  return make_visual(dpy, -1);
}

GLXContext glXCreateNewContext(Display *dpy, GLXFBConfig config, int renderType,
                               GLXContext share, Bool direct)
{
  (void)dpy;
  (void)config;
  (void)renderType;
  (void)share;
  (void)direct;
  return &the_context;
}

Bool glXMakeContextCurrent(Display *dpy, GLXDrawable draw, GLXDrawable read, GLXContext ctx)
{
  (void)dpy;
  (void)draw;
  (void)read;
  current_context = ctx;
  return True;
}

int glXGetFBConfigAttrib(Display *dpy, GLXFBConfig config, int attribute, int *value)
{
  (void)config;
  if (value == NULL) {
    return GLX_BAD_ATTRIBUTE;
  }
  return config_value(dpy, attribute, value);
}

void glXWaitGL(void)
{
}

void glXWaitX(void)
{
}

void glXCopyContext(Display *dpy, GLXContext src, GLXContext dst, unsigned long mask)
{
  (void)dpy;
  (void)src;
  (void)dst;
  (void)mask;
}

#define GL_PROC(name) { #name, (void *)name }

typedef struct {
  const char *name;
  void *fn;
} gl_proc;

static const gl_proc procs[] = {
  GL_PROC(glGetError),
  GL_PROC(glGetString),
  GL_PROC(glGetIntegerv),
  GL_PROC(glGetFloatv),
  GL_PROC(glIsEnabled),
  GL_PROC(glEnable),
  GL_PROC(glDisable),
  GL_PROC(glClearColor),
  GL_PROC(glClearDepth),
  GL_PROC(glClearStencil),
  GL_PROC(glClear),
  GL_PROC(glViewport),
  GL_PROC(glScissor),
  GL_PROC(glMatrixMode),
  GL_PROC(glLoadIdentity),
  GL_PROC(glLoadMatrixf),
  GL_PROC(glMultMatrixf),
  GL_PROC(glTranslatef),
  GL_PROC(glScalef),
  GL_PROC(glRotatef),
  GL_PROC(glPushMatrix),
  GL_PROC(glPopMatrix),
  GL_PROC(glBegin),
  GL_PROC(glEnd),
  GL_PROC(glVertex2f),
  GL_PROC(glVertex3f),
  GL_PROC(glVertex3fv),
  GL_PROC(glVertex4f),
  GL_PROC(glColor3f),
  GL_PROC(glColor4f),
  GL_PROC(glColor4ub),
  GL_PROC(glColor4ubv),
  GL_PROC(glTexCoord2f),
  GL_PROC(glTexCoord2fv),
  GL_PROC(glTexCoord3f),
  GL_PROC(glNormal3f),
  GL_PROC(glNormal3fv),
  GL_PROC(glBlendFunc),
  GL_PROC(glDepthFunc),
  GL_PROC(glDepthMask),
  GL_PROC(glCullFace),
  GL_PROC(glFrontFace),
  GL_PROC(glShadeModel),
  GL_PROC(glAlphaFunc),
  GL_PROC(glColorMask),
  GL_PROC(glDepthRange),
  GL_PROC(glPolygonOffset),
  GL_PROC(glLineWidth),
  GL_PROC(glPointSize),
  GL_PROC(glPolygonMode),
  GL_PROC(glHint),
  GL_PROC(glStencilFunc),
  GL_PROC(glStencilOp),
  GL_PROC(glStencilMask),
  GL_PROC(glFogf),
  GL_PROC(glFogi),
  GL_PROC(glFogfv),
  GL_PROC(glTexEnvi),
  GL_PROC(glTexEnvf),
  GL_PROC(glTexEnvfv),
  GL_PROC(glTexEnviv),
  GL_PROC(glTexGeni),
  GL_PROC(glTexGenf),
  GL_PROC(glTexGenfv),
  GL_PROC(glGenTextures),
  GL_PROC(glDeleteTextures),
  GL_PROC(glBindTexture),
  GL_PROC(glTexParameteri),
  GL_PROC(glTexParameterf),
  GL_PROC(glTexImage2D),
  GL_PROC(glTexSubImage2D),
  GL_PROC(glPixelStorei),
  GL_PROC(glEnableClientState),
  GL_PROC(glDisableClientState),
  GL_PROC(glVertexPointer),
  GL_PROC(glColorPointer),
  GL_PROC(glTexCoordPointer),
  GL_PROC(glNormalPointer),
  GL_PROC(glDrawArrays),
  GL_PROC(glDrawElements),
  GL_PROC(glActiveTexture),
  GL_PROC(glClientActiveTexture),
  GL_PROC(glActiveTextureARB),
  GL_PROC(glClientActiveTextureARB),
  GL_PROC(glMultiTexCoord1f),
  GL_PROC(glMultiTexCoord2f),
  GL_PROC(glMultiTexCoord2fv),
  GL_PROC(glMultiTexCoord3f),
  GL_PROC(glMultiTexCoord4f),
  GL_PROC(glMultiTexCoord1fARB),
  GL_PROC(glMultiTexCoord2fARB),
  GL_PROC(glMultiTexCoord2fvARB),
  GL_PROC(glMultiTexCoord3fARB),
  GL_PROC(glMultiTexCoord4fARB),
  GL_PROC(glFlush),
  GL_PROC(glFinish),
  GL_PROC(glXSwapBuffers),
  GL_PROC(glXGetProcAddress),
  GL_PROC(glXGetProcAddressARB),
};

void *glXGetProcAddress(const GLubyte *name)
{
  unsigned i;
  const char *s = (const char *)name;
  if (s == NULL) {
    return NULL;
  }
  for (i = 0; i < sizeof(procs) / sizeof(procs[0]); i++) {
    if (strcmp(procs[i].name, s) == 0) {
      return procs[i].fn;
    }
  }
  return NULL;
}

void *glXGetProcAddressARB(const GLubyte *name)
{
  return glXGetProcAddress(name);
}

#endif
