#include "third_party/gl_core/gl_core_3_1.h"
#include <SDL.h>
#include <stdio.h>
#include <stdbool.h>
#include "types.h"
#include "util.h"
#include "glsl_shader.h"
#include "config.h"

#define CODE(...) #__VA_ARGS__

// Not in gl_core_3_1.h: from OpenGL 3.3 and OpenGL ES 3.0.
#define GL_TEXTURE_SWIZZLE_R 0x8E42
#define GL_TEXTURE_SWIZZLE_B 0x8E44

static SDL_Window *g_window;
static SDL_GLContext g_context;
static uint8 *g_screen_buffer;
static size_t g_screen_buffer_size;
static int g_draw_width, g_draw_height;
static unsigned int g_program, g_VAO;
static unsigned int g_between_program;
static GlTextureWithSize g_texture, g_world_texture;
static bool g_has_world;
static bool g_wants_between;
static GlslShader *g_glsl_shader;
static bool g_opengl_es;

bool OpenGLRenderer_CanDrawBetween();

static void GL_APIENTRY MessageCallback(GLenum source,
                GLenum type,
                GLuint id,
                GLenum severity,
                GLsizei length,
                const GLchar *message,
                const void *userParam) {
  if (type == GL_DEBUG_TYPE_OTHER)
    return;

  fprintf(stderr, "GL CALLBACK: %s type = 0x%x, severity = 0x%x, message = %s\n",
          (type == GL_DEBUG_TYPE_ERROR ? "** GL ERROR **" : ""),
          type, severity, message);
  if (type == GL_DEBUG_TYPE_ERROR)
    Die("OpenGL error!\n");
}

// Ours: draws an in-between picture (src/between.h) without a shader file, as BetweenColor in
// shaders/diorama-view.glsl does. It is as sharp or as soft as the filter makes the frames.
static const char kBetweenShader[] = CODE(
  precision highp float;
  precision highp int;
  out vec4 FragColor;
  in vec2 TexCoord;
  uniform highp sampler2D Frame;
  uniform highp sampler2D World;
  uniform vec2 GroundShift;
  uniform float Soft;
  float Cover(vec2 from) {
    vec2 c = clamp((0.5 - abs(from)) / Soft + 0.5, 0.0, 1.0);
    return c.x * c.y;
  }
  void main() {
    ivec2 most = textureSize(World, 0) - 1;
    vec2 at = TexCoord * vec2(textureSize(World, 0));
    ivec2 first = ivec2(floor(at - 0.5));
    vec4 ground = vec4(0.0), sprite = vec4(0.0), any = vec4(0.0), hud = vec4(0.0);
    for (int i = 0; i < 9; i++) {
      ivec2 p = first + ivec2(i % 3, i / 3), q = clamp(p, ivec2(0), most);
      vec4 world = texelFetch(World, q, 0), frame = texelFetch(Frame, q, 0);
      vec2 from = at - vec2(p) - 0.5;
      int tag = int(world.a * 255.0 + 0.5), layer = tag & 15;
      float with_ground = Cover(from + GroundShift);
      any += vec4(world.rgb, 1.0) * with_ground;
      if (layer == 4 || layer == 6)
        sprite += vec4(world.rgb, 1.0) * Cover(from + 0.5 * vec2(float(tag >> 6 & 1), float(tag >> 5 & 1)));
      else
        ground += vec4(world.rgb, 1.0) * with_ground;
      if ((int(frame.a * 255.0 + 0.5) & 15) == 2 || frame.rgb != world.rgb)
        hud += vec4(frame.rgb, 1.0) * Cover(from);
    }
    sprite /= max(sprite.a, 1.0);
    vec3 below = ground.a > 0.01 ? ground.rgb / ground.a : any.rgb / max(any.a, 0.01);
    vec3 color = below * (1.0 - sprite.a) + sprite.rgb;
    FragColor = vec4(color * (1.0 - hud.a) + hud.rgb, 1.0);
  }
);

static unsigned int MakeBetweenProgram(unsigned int vs) {
  const char *parts[2] = { g_opengl_es ? "#version 300 es\n" : "#version 330 core\n", kBetweenShader };
  char infolog[512];
  int success;
  unsigned int fs = glCreateShader(GL_FRAGMENT_SHADER), program = glCreateProgram();
  glShaderSource(fs, 2, parts, NULL);
  glCompileShader(fs);
  glAttachShader(program, vs);
  glAttachShader(program, fs);
  glLinkProgram(program);
  glGetProgramiv(program, GL_LINK_STATUS, &success);
  if (!success) {
    glGetShaderInfoLog(fs, 512, NULL, infolog);
    printf("%s\n", infolog);
    return 0;
  }
  return program;
}

static bool OpenGLRenderer_Init(SDL_Window *window) {
  g_window = window;
  g_context = SDL_GL_CreateContext(window);
  if (g_context == NULL) {
    printf("Failed to create the OpenGL context: %s\n", SDL_GetError());
    return false;
  }

  SDL_GL_SetSwapInterval(1);
  ogl_LoadFunctions();

  if (!g_opengl_es) {
    if (!ogl_IsVersionGEQ(3, 3))
      Die("You need OpenGL 3.3");
  } else {
    int majorVersion = 0, minorVersion = 0;
    SDL_GL_GetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, &majorVersion);
    SDL_GL_GetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, &minorVersion);
    if (majorVersion < 3)
      Die("You need OpenGL ES 3.0");

  }

  if (kDebugFlag) {
    glEnable(GL_DEBUG_OUTPUT);
    glEnable(GL_DEBUG_OUTPUT_SYNCHRONOUS);
    glDebugMessageCallback(MessageCallback, 0);
  }

  glGenTextures(1, &g_texture.gl_texture);
  glGenTextures(1, &g_world_texture.gl_texture);

  static const float kVertices[] = {
    // positions          // texture coords
    -1.0f,  1.0f, 0.0f,   0.0f, 0.0f, // top left
    -1.0f, -1.0f, 0.0f,   0.0f, 1.0f, // bottom left
     1.0f,  1.0f, 0.0f,   1.0f, 0.0f, // top right
     1.0f, -1.0f, 0.0f,   1.0f, 1.0f,  // bottom right
  };

  // create a vertex buffer object
  unsigned int vbo;
  glGenBuffers(1, &vbo);

  // vertex array object
  glGenVertexArrays(1, &g_VAO);
  // 1. bind Vertex Array Object
  glBindVertexArray(g_VAO);
  // 2. copy our vertices array in a buffer for OpenGL to use
  glBindBuffer(GL_ARRAY_BUFFER, vbo);
  glBufferData(GL_ARRAY_BUFFER, sizeof(kVertices), kVertices, GL_STATIC_DRAW);
  // position attribute
  glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 5 * sizeof(float), (void *)0);
  glEnableVertexAttribArray(0);
  // texture coord attribute
  glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 5 * sizeof(float), (void *)(3 * sizeof(float)));
  glEnableVertexAttribArray(1);

  // vertex shader
  const GLchar *vs_code_core = "#version 330 core\n" CODE(
  layout(location = 0) in vec3 aPos;
  layout(location = 1) in vec2 aTexCoord;
  out vec2 TexCoord;
  void main() {
    gl_Position = vec4(aPos, 1.0);
    TexCoord = vec2(aTexCoord.x, aTexCoord.y);
  }
);

  const GLchar *vs_code_es = "#version 300 es\n" CODE(
  layout(location = 0) in vec3 aPos;
  layout(location = 1) in vec2 aTexCoord;
  out vec2 TexCoord;
  void main() {
    gl_Position = vec4(aPos, 1.0);
    TexCoord = vec2(aTexCoord.x, aTexCoord.y);
  }
);

  const GLchar *vs_code = g_opengl_es ? vs_code_es : vs_code_core;
  unsigned int vs = glCreateShader(GL_VERTEX_SHADER);
  glShaderSource(vs, 1, &vs_code, NULL);
  glCompileShader(vs);

  int success;
  char infolog[512];
  glGetShaderiv(vs, GL_COMPILE_STATUS, &success);
  if (!success) {
    glGetShaderInfoLog(vs, 512, NULL, infolog);
    printf("%s\n", infolog);
  }

  // fragment shader
  const GLchar *fs_code_core = "#version 330 core\n" CODE(
  out vec4 FragColor;
  in vec2 TexCoord;
  // texture samplers
  uniform sampler2D texture1;
  void main() {
    FragColor = texture(texture1, TexCoord);
  }
);

  const GLchar *fs_code_es = "#version 300 es\n" CODE(
  precision mediump float;
  out vec4 FragColor;
  in vec2 TexCoord;
  // texture samplers
  uniform sampler2D texture1;
  void main() {
    FragColor = texture(texture1, TexCoord);
  }
);


  const GLchar *fs_code = g_opengl_es ? fs_code_es : fs_code_core;
  unsigned int fs = glCreateShader(GL_FRAGMENT_SHADER);
  glShaderSource(fs, 1, &fs_code, NULL);
  glCompileShader(fs);

  glGetShaderiv(fs, GL_COMPILE_STATUS, &success);
  if (!success) {
    glGetShaderInfoLog(fs, 512, NULL, infolog);
    printf("%s\n", infolog);
  }

  // create program
  int program = g_program = glCreateProgram();
  glAttachShader(program, vs);
  glAttachShader(program, fs);
  glLinkProgram(program);
  glGetProgramiv(program, GL_LINK_STATUS, &success);

  if (!success) {
    glGetProgramInfoLog(program, 512, NULL, infolog);
    printf("%s\n", infolog);
  }

  if (g_config.shader)
    g_glsl_shader = GlslShader_CreateFromFile(g_config.shader, g_opengl_es);
  if (g_wants_between && g_glsl_shader == NULL)
    g_between_program = MakeBetweenProgram(vs);
  
  return true;
}

// Ours: the iPad app and the Android app start the game again in the same process, and then this renderer too.
static void OpenGLRenderer_Destroy() {
  if (g_glsl_shader)
    GlslShader_Destroy(g_glsl_shader);
  g_glsl_shader = NULL;
  g_between_program = 0;
  // The game can start again with other settings, and FrameRate = 120 needs a larger buffer.
  free(g_screen_buffer);
  g_screen_buffer = NULL;
  g_screen_buffer_size = 0;
  memset(&g_texture, 0, sizeof(g_texture));
  memset(&g_world_texture, 0, sizeof(g_world_texture));
  SDL_GL_DeleteContext(g_context);
  g_context = NULL;
}

static void OpenGLRenderer_BeginDraw(int width, int height, uint8 **pixels, int *pitch) {
  int size = width * height;

  if (size > g_screen_buffer_size) {
    g_screen_buffer_size = size;
    free(g_screen_buffer);
    // The frame and the world picture, and both of an in-between picture.
    g_screen_buffer = malloc((size_t)size * 4 * (g_wants_between ? 4 : 2));
  }

  g_draw_width = width;
  g_draw_height = height;
  g_has_world = false;
  *pixels = g_screen_buffer;
  *pitch = width * 4;
}

// Ours: after BeginDraw, where to draw the world picture of this frame (Ppu.worldOffset), or
// NULL when no shader wants it.
uint8 *OpenGLRenderer_WorldPixels() {
  g_has_world = g_glsl_shader != NULL && g_glsl_shader->wants_world;
  return g_has_world || OpenGLRenderer_CanDrawBetween() ? g_screen_buffer + (size_t)g_draw_width * g_draw_height * 4 : NULL;
}

// Ours: before the window opens, whether the game wants to draw in-between pictures.
void OpenGLRenderer_WantBetween(bool on) {
  g_wants_between = on;
}

// Whether it can: a shader file has to know them, since it draws the picture.
bool OpenGLRenderer_CanDrawBetween() {
  return g_wants_between && (g_glsl_shader ? g_glsl_shader->wants_world && g_glsl_shader->knows_between : g_between_program != 0);
}

// After BeginDraw, where to draw an in-between picture. Its world picture comes after it, as the
// frame's does.
uint8 *OpenGLRenderer_BetweenPixels() {
  return g_screen_buffer + (size_t)g_draw_width * g_draw_height * 4 * 2;
}

static void UploadTexture(GlTextureWithSize *texture, const uint8 *pixels) {
  GLenum type = g_opengl_es ? GL_UNSIGNED_BYTE : GL_UNSIGNED_INT_8_8_8_8_REV;
  GLenum format = g_opengl_es ? GL_RGBA : GL_BGRA;
  glBindTexture(GL_TEXTURE_2D, texture->gl_texture);
  if (g_opengl_es) {
    // Ours: BGRA is no format of OpenGL ES itself, and Android devices refuse it. So the texture
    // takes the bytes as RGBA, and gives red and blue the other way round.
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_R, GL_BLUE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_B, GL_RED);
  }
  if (g_draw_width == texture->width && g_draw_height == texture->height) {
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, g_draw_width, g_draw_height, format, type, pixels);
  } else {
    texture->width = g_draw_width;
    texture->height = g_draw_height;
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, g_draw_width, g_draw_height, 0, format, type, pixels);
  }
}

static void Present(const uint8 *pixels, const uint8 *world, const float *ground_shift) {
  int drawable_width, drawable_height;

  SDL_GL_GetDrawableSize(g_window, &drawable_width, &drawable_height);
  
  int viewport_width = drawable_width, viewport_height = drawable_height;

  if (!g_config.ignore_aspect_ratio) {
    if (viewport_width * g_draw_height < viewport_height * g_draw_width)
      viewport_height = viewport_width * g_draw_height / g_draw_width;  // limit height
    else
      viewport_width = viewport_height * g_draw_width / g_draw_height;  // limit width
    // A frame of the screen's shape is made of whole pixels, which can leave a thin black line.
    if ((drawable_width - viewport_width) * 100 < drawable_width)
      viewport_width = drawable_width;
    if ((drawable_height - viewport_height) * 100 < drawable_height)
      viewport_height = drawable_height;
  }

  int viewport_x = (drawable_width - viewport_width) >> 1;
  int viewport_y = (drawable_height - viewport_height) >> 1;

  if (world) {
    UploadTexture(&g_world_texture, world);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
  }
  UploadTexture(&g_texture, pixels);

  glClearColor(0.0f, 0.0f, 0.0f, 1.0f);
  glClear(GL_COLOR_BUFFER_BIT);

  if (g_glsl_shader == NULL) {
    glViewport(viewport_x, viewport_y, viewport_width, viewport_height);
    glUseProgram(g_program);
    int filter = g_config.linear_filtering ? GL_LINEAR : GL_NEAREST;
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, filter);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, filter);
    if (ground_shift) {
      glUseProgram(g_between_program);
      glUniform1i(glGetUniformLocation(g_between_program, "Frame"), 0);
      glUniform1i(glGetUniformLocation(g_between_program, "World"), 1);
      glUniform2fv(glGetUniformLocation(g_between_program, "GroundShift"), 1, ground_shift);
      glUniform1f(glGetUniformLocation(g_between_program, "Soft"), g_config.linear_filtering ? 1.0f : 1e-4f);
      glActiveTexture(GL_TEXTURE1);
      glBindTexture(GL_TEXTURE_2D, g_world_texture.gl_texture);
      glActiveTexture(GL_TEXTURE0);
    }
    glBindVertexArray(g_VAO);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
  } else {
    g_glsl_shader->world_texture = world ? g_world_texture.gl_texture : 0;
    g_glsl_shader->is_between = ground_shift != NULL;
    memcpy(g_glsl_shader->ground_shift, ground_shift ? ground_shift : (float[2]) { 0, 0 }, sizeof(float) * 2);
    GlslShader_Render(g_glsl_shader, &g_texture, viewport_x, viewport_y, viewport_width, viewport_height);
  }

  SDL_GL_SwapWindow(g_window);
}

static void OpenGLRenderer_EndDraw() {
  Present(g_screen_buffer, g_has_world ? g_screen_buffer + (size_t)g_draw_width * g_draw_height * 4 : NULL, NULL);
}

// Ours: shows the in-between picture at BetweenPixels. EndDraw then shows the frame.
void OpenGLRenderer_PresentBetween(const float ground_shift[2]) {
  const uint8 *pixels = OpenGLRenderer_BetweenPixels();
  Present(pixels, pixels + (size_t)g_draw_width * g_draw_height * 4, ground_shift);
}

static const struct RendererFuncs kOpenGLRendererFuncs = {
  &OpenGLRenderer_Init,
  &OpenGLRenderer_Destroy,
  &OpenGLRenderer_BeginDraw,
  &OpenGLRenderer_EndDraw,
};

void OpenGLRenderer_Create(struct RendererFuncs *funcs, bool use_opengl_es) {
  g_opengl_es = use_opengl_es;
  if (!g_opengl_es) {
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_CORE);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 3);
  } else {
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_ES);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 0);
    // Ours: SDL2's defaults give a screen of 16 bits a pixel on iOS, and a depth buffer.
    SDL_GL_SetAttribute(SDL_GL_RED_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_GREEN_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_BLUE_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_DEPTH_SIZE, 0);
  }
  *funcs = kOpenGLRendererFuncs;
}

