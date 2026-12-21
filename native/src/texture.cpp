// Copyright (c) 2026, the dart_picam authors. BSD-style license, see LICENSE.
#include "texture.hpp"

#ifndef PICAM_TEXTURE
std::unique_ptr<picam::PreviewTexture> picam::PreviewTexture::create() { return {}; }
#else
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <GLES2/gl2ext.h>
#include <drm_fourcc.h>
#include <dlfcn.h>
#include <cstdlib>
#include <cstdio>
#include <mutex>
#include <array>

namespace picam {
namespace {

// Private flutter-pi texture_registry.h ABI (edda7f9). No link dependency
// on the embedder. Only use its OpenGL renderer, never Vulkan or software.
struct Frame {
	struct {
		GLenum target;
		GLuint name;
		GLuint format;
		size_t width, height;
	} gl;
	void (*destroy)(const Frame *, void *);
	void *userdata;
};

template<typename T> T symbol(const char *name)
{
	return reinterpret_cast<T>(dlsym(RTLD_DEFAULT, name));
}

struct Api {
	void **host = symbol<void **>("flutterpi");
	bool (*hasGl)(void *) = symbol<decltype(hasGl)>("flutterpi_has_gl_renderer");
	void *(*renderer)(void *) = symbol<decltype(renderer)>("flutterpi_get_gl_renderer");
	EGLDisplay (*display)(void *) = symbol<decltype(display)>("gl_renderer_get_egl_display");
	EGLContext (*context)(void *) = symbol<decltype(context)>("gl_renderer_create_context");
	void *(*create)(void *) = symbol<decltype(create)>("flutterpi_create_texture");
	void (*destroy)(void *) = symbol<decltype(destroy)>("texture_destroy");
	int64_t (*id)(void *) = symbol<decltype(id)>("texture_get_id");
	int (*push)(void *, const Frame *) = symbol<decltype(push)>("texture_push_frame");

	bool available() const
	{
		return host && *host && hasGl && renderer && display && context && create && destroy &&
		       id && push && hasGl(*host);
	}
};

const Api api;

struct Context {
	EGLDisplay display;
	EGLContext context;
	std::mutex mutex;
	Context(EGLDisplay d, EGLContext c) : display(d), context(c) {}
	~Context() { eglDestroyContext(display, context); }

	// The engine can drop a frame on another thread with its own context.
	struct Current {
		Context &owner;
		std::lock_guard<std::mutex> lock;
		EGLDisplay previous = eglGetCurrentDisplay();
		EGLSurface draw = eglGetCurrentSurface(EGL_DRAW), read = eglGetCurrentSurface(EGL_READ);
		EGLContext saved = eglGetCurrentContext();
		bool ok;
		explicit Current(Context &c) : owner(c), lock(c.mutex),
			ok(eglMakeCurrent(c.display, EGL_NO_SURFACE, EGL_NO_SURFACE, c.context)) {}
		~Current()
		{
			if (ok)
				eglMakeCurrent(previous ? previous : owner.display, draw, read, saved);
		}
	};
};

struct Pool;
struct Output {
	std::weak_ptr<Pool> pool;
	int width = 0, height = 0;
	std::shared_ptr<Context> context;
	GLuint name = 0;
	static void release(const Frame *, void *data);
	~Output()
	{
		if (name) {
			Context::Current current(*context);
			if (current.ok)
				glDeleteTextures(1, &name);
		}
	}
};

// Flutter owns each loan until its final release callback, even after
// detach. The weak link keeps outstanding loans from retaining idle ones.
struct Pool : std::enable_shared_from_this<Pool> {
	std::mutex mutex;
	std::array<std::unique_ptr<Output>, 4> idle;
	size_t available = 0, allocated = 0;

	std::unique_ptr<Output> acquire(const std::shared_ptr<Context> &ctx)
	{
		std::lock_guard lock(mutex);
		if (available)
			return std::move(idle[--available]);
		if (allocated == idle.size())
			return {};
		auto out = std::unique_ptr<Output>(new (std::nothrow) Output);
		if (out) {
			out->context = ctx;
			out->pool = weak_from_this();
			++allocated;
		}
		return out;
	}
};

void Output::release(const Frame *, void *data)
{
	std::unique_ptr<Output> out(static_cast<Output *>(data));
	if (auto pool = out->pool.lock()) {
		std::lock_guard lock(pool->mutex);
		pool->idle[pool->available++] = std::move(out);
	}
}

class GlTexture final : public PreviewTexture {
	std::shared_ptr<Context> ctx_;
	std::shared_ptr<Pool> pool_ = std::make_shared<Pool>();
	void *texture_ = nullptr;
	bool trace_ = std::getenv("PICAM_TEXTURE_LOG") != nullptr;
	bool first_ = true;
	GLuint program_ = 0, input_ = 0, fbo_ = 0;
	PFNEGLCREATEIMAGEKHRPROC import_ = reinterpret_cast<PFNEGLCREATEIMAGEKHRPROC>(eglGetProcAddress("eglCreateImageKHR"));
	PFNEGLDESTROYIMAGEKHRPROC discard_ = reinterpret_cast<PFNEGLDESTROYIMAGEKHRPROC>(eglGetProcAddress("eglDestroyImageKHR"));
	PFNGLEGLIMAGETARGETTEXTURE2DOESPROC bind_ = reinterpret_cast<PFNGLEGLIMAGETARGETTEXTURE2DOESPROC>(eglGetProcAddress("glEGLImageTargetTexture2DOES"));

	bool fail(const char *step, unsigned code = 0) const
	{
		if (trace_)
			std::fprintf(stderr, "picam: GPU %s failed (0x%x), using RGBA\n", step, code);
		return false;
	}

	bool shader(GLenum type, const char *source)
	{
		GLuint s = glCreateShader(type);
		glShaderSource(s, 1, &source, nullptr);
		glCompileShader(s);
		GLint ok = 0;
		glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
		if (!ok) {
			if (trace_) {
				char log[2048]{};
				glGetShaderInfoLog(s, sizeof(log), nullptr, log);
				std::fprintf(stderr, "picam: %s shader: %s\n",
					     type == GL_VERTEX_SHADER ? "vertex" : "fragment", log);
			}
			glDeleteShader(s);
			return false;
		}
		glAttachShader(program_, s);
		glDeleteShader(s);
		return true;
	}

public:
	bool init()
	{
		if (!api.available() || !import_ || !discard_ || !bind_)
			return fail("flutter-pi or EGL entry points");
		void *renderer = api.renderer(*api.host);
		if (!renderer)
			return fail("OpenGL renderer");
		auto context = api.context(renderer);
		if (!context)
			return fail("context creation", eglGetError());
		ctx_ = std::make_shared<Context>(api.display(renderer), context);
		{
			Context::Current current(*ctx_);
			if (!current.ok)
				return fail("eglMakeCurrent", eglGetError());
			program_ = glCreateProgram();
			if (!shader(GL_VERTEX_SHADER, "attribute vec2 p; varying vec2 uv;"
			       "void main(){uv=(p+1.0)*0.5;gl_Position=vec4(p,0.,1.);}") ||
			    !shader(GL_FRAGMENT_SHADER, "#extension GL_OES_EGL_image_external : require\n"
			       "precision mediump float; varying vec2 uv; uniform samplerExternalOES tex;"
			       "void main(){gl_FragColor=texture2D(tex,uv);}"))
				return false;
			glBindAttribLocation(program_, 0, "p");
			glLinkProgram(program_);
			GLint linked = 0;
			glGetProgramiv(program_, GL_LINK_STATUS, &linked);
			if (!linked) {
				if (trace_) {
					char log[2048]{};
					glGetProgramInfoLog(program_, sizeof(log), nullptr, log);
					std::fprintf(stderr, "picam: GPU program link: %s\n", log);
				}
				return false;
			}
			glUseProgram(program_);
			glGenTextures(1, &input_);
			glGenFramebuffers(1, &fbo_);
			glBindFramebuffer(GL_FRAMEBUFFER, fbo_);
			glEnableVertexAttribArray(0);
			if (auto error = glGetError())
				return fail("initialization", error);
		}
		texture_ = api.create(*api.host);
		return texture_ != nullptr || fail("texture registration");
	}

	~GlTexture() override
	{
		if (texture_)
			api.destroy(texture_);
		if (ctx_) {
			Context::Current current(*ctx_);
			if (current.ok) {
				glDeleteFramebuffers(1, &fbo_);
				glDeleteTextures(1, &input_);
				glUseProgram(0);
				glDeleteProgram(program_);
			}
		}
	}

	int64_t id() const override { return api.id(texture_); }

	Result draw(const DmaPlane p[3], int w, int h, YuvMatrix matrix) override
	{
		auto loan = pool_->acquire(ctx_);
		if (!loan) {
			if (pool_->allocated == pool_->idle.size())
				return Result::Busy; // Drop this preview, never overwrite a submitted texture.
			fail("output allocation");
			return Result::Failed;
		}
		if (!render(p, w, h, matrix, *loan))
			return Result::Failed;
		auto *out = loan.release();
		Frame frame{ { GL_TEXTURE_2D, out->name, GL_RGBA8_OES, size_t(w), size_t(h) },
			     Output::release, out };
		// push can synchronously release the old frame. Never hold the GL lock here.
		if (auto error = api.push(texture_, &frame)) {
			Output::release(nullptr, out);
			fail("texture submission", error);
			return Result::Failed;
		}
		if (trace_ && first_)
			std::fprintf(stderr, "picam: GPU texture %lld submitted %dx%d\n",
				     static_cast<long long>(id()), w, h);
		first_ = false;
		return Result::Submitted;
	}

private:
	bool render(const DmaPlane p[3], int w, int h, YuvMatrix matrix, Output &out)
	{
		Context::Current current(*ctx_);
		if (!current.ok)
			return fail("eglMakeCurrent", eglGetError());
		const EGLint attrs[] = {
			EGL_WIDTH, w, EGL_HEIGHT, h, EGL_LINUX_DRM_FOURCC_EXT, DRM_FORMAT_YUV420,
			EGL_DMA_BUF_PLANE0_FD_EXT, p[0].fd, EGL_DMA_BUF_PLANE0_OFFSET_EXT, p[0].offset, EGL_DMA_BUF_PLANE0_PITCH_EXT, p[0].pitch,
			EGL_DMA_BUF_PLANE1_FD_EXT, p[1].fd, EGL_DMA_BUF_PLANE1_OFFSET_EXT, p[1].offset, EGL_DMA_BUF_PLANE1_PITCH_EXT, p[1].pitch,
			EGL_DMA_BUF_PLANE2_FD_EXT, p[2].fd, EGL_DMA_BUF_PLANE2_OFFSET_EXT, p[2].offset, EGL_DMA_BUF_PLANE2_PITCH_EXT, p[2].pitch,
			EGL_YUV_COLOR_SPACE_HINT_EXT, matrix == YuvMatrix::Limited709 ? EGL_ITU_REC709_EXT : EGL_ITU_REC601_EXT,
			EGL_SAMPLE_RANGE_HINT_EXT, matrix == YuvMatrix::Full601 ? EGL_YUV_FULL_RANGE_EXT : EGL_YUV_NARROW_RANGE_EXT,
			EGL_NONE
		};
		auto image = import_(ctx_->display, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, nullptr, attrs);
		if (!image)
			return fail("DMA-BUF import", eglGetError());
		glBindTexture(GL_TEXTURE_EXTERNAL_OES, input_);
		bind_(GL_TEXTURE_EXTERNAL_OES, image);
		discard_(ctx_->display, image);
		if (auto error = glGetError())
			return fail("EGLImage binding", error);
		if (!out.name)
			glGenTextures(1, &out.name);
		if (out.width != w || out.height != h) {
			glBindTexture(GL_TEXTURE_2D, out.name);
			glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
			glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
			glBindTexture(GL_TEXTURE_2D, 0);
			if (auto error = glGetError())
				return fail("RGBA allocation", error);
			out.width = w;
			out.height = h;
			if (trace_)
				std::fprintf(stderr, "picam: allocated GPU output %u %dx%d\n", out.name, w, h);
		}
		glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, out.name, 0);
		auto status = glCheckFramebufferStatus(GL_FRAMEBUFFER);
		if (status != GL_FRAMEBUFFER_COMPLETE)
			return fail("framebuffer", status);
		static constexpr GLfloat vertices[] = { -1, -1, 3, -1, -1, 3 };
		glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, vertices);
		glViewport(0, 0, w, h);
		glDrawArrays(GL_TRIANGLES, 0, 3);
		// Complete sampling before returning the DMA-BUF to libcamera/the USB pool.
		glFinish();
		auto error = glGetError();
		return !error || fail("render", error);
	}
};
} // namespace

std::unique_ptr<PreviewTexture> PreviewTexture::create()
{
	if (std::getenv("PICAM_DISABLE_TEXTURE"))
		return {};
	auto result = std::make_unique<GlTexture>();
	if (!result->init())
		return {};
	return result;
}
} // namespace picam
#endif
