/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * soft_frame.cpp - YUYV and Motion JPEG frames to planar YUV420.
 */
#include "soft_frame.hpp"

#include <algorithm>
#include <cerrno>
#include <csetjmp>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include <fcntl.h>
#include <linux/dma-buf.h>
#include <linux/dma-heap.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#include <jpeglib.h>

#if defined(__aarch64__) || defined(__ARM_NEON)
#include <arm_neon.h>
#define PICAM_HAVE_NEON 1
#endif

namespace picam {

namespace {

/* As rpicam-apps: the heap the video drivers can import from. */
const char *const kHeaps[] = { "/dev/dma_heap/vidbuf_cached", "/dev/dma_heap/linux,cma" };

int open_heap()
{
	for (const char *name : kHeaps) {
		int fd = open(name, O_RDWR | O_CLOEXEC);
		if (fd >= 0)
			return fd;
	}
	return -1;
}

void sync_dmabuf(int fd, uint64_t flags)
{
	if (fd < 0)
		return;
	dma_buf_sync sync = {};
	sync.flags = flags;
	while (ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync) < 0 && (errno == EINTR || errno == EAGAIN)) {
	}
}

struct ErrorManager {
	jpeg_error_mgr pub;
	jmp_buf jump;
	char message[JMSG_LENGTH_MAX];
};

void on_error(j_common_ptr cinfo)
{
	ErrorManager *manager = reinterpret_cast<ErrorManager *>(cinfo->err);
	(*cinfo->err->format_message)(cinfo, manager->message);
	longjmp(manager->jump, 1);
}

/* a damaged frame of a webcam is no reason to write to stderr */
void on_message(j_common_ptr)
{
}

inline void average_rows(const uint8_t *a, const uint8_t *b, uint8_t *dst, uint32_t count)
{
	for (uint32_t i = 0; i < count; i++)
		dst[i] = static_cast<uint8_t>((a[i] + b[i] + 1) >> 1);
}

/* Averages the pixels of `src` covered by every pixel of `dst`. */
void scale_plane(const uint8_t *src, uint32_t src_stride, uint32_t sw, uint32_t sh, uint8_t *dst,
		 uint32_t dst_stride, uint32_t dw, uint32_t dh)
{
	if (!sw || !sh || !dw || !dh)
		return;
	if (sw == dw && sh == dh) {
		for (uint32_t r = 0; r < dh; r++)
			memcpy(dst + static_cast<size_t>(r) * dst_stride, src + static_cast<size_t>(r) * src_stride, dw);
		return;
	}
	if (sw == 2 * dw && sh == 2 * dh) {
		for (uint32_t r = 0; r < dh; r++) {
			const uint8_t *a = src + static_cast<size_t>(2 * r) * src_stride;
			const uint8_t *b = a + src_stride;
			uint8_t *d = dst + static_cast<size_t>(r) * dst_stride;
			for (uint32_t x = 0; x < dw; x++)
				d[x] = static_cast<uint8_t>((a[2 * x] + a[2 * x + 1] + b[2 * x] + b[2 * x + 1] + 2) >> 2);
		}
		return;
	}
	if (sw == 3 * dw && sh == 3 * dh) {
		for (uint32_t r = 0; r < dh; r++) {
			const auto *a = src + static_cast<size_t>(3 * r) * src_stride;
			const auto *b = a + src_stride;
			const auto *c = b + src_stride;
			auto *d = dst + static_cast<size_t>(r) * dst_stride;
			for (uint32_t x = 0; x < dw; x++) {
				const uint32_t i = 3 * x;
				const int sum = a[i] + a[i + 1] + a[i + 2] +
						b[i] + b[i + 1] + b[i + 2] +
						c[i] + c[i + 1] + c[i + 2];
				d[x] = static_cast<uint8_t>((sum + 4) / 9);
			}
		}
		return;
	}
	std::vector<uint32_t> x0(dw), x1(dw);
	for (uint32_t x = 0; x < dw; x++) {
		x0[x] = static_cast<uint32_t>(static_cast<uint64_t>(x) * sw / dw);
		x1[x] = std::max(x0[x] + 1, static_cast<uint32_t>(static_cast<uint64_t>(x + 1) * sw / dw));
		x1[x] = std::min(x1[x], sw);
	}
	std::vector<uint32_t> sums(dw);
	for (uint32_t r = 0; r < dh; r++) {
		uint32_t y0 = static_cast<uint32_t>(static_cast<uint64_t>(r) * sh / dh);
		uint32_t y1 = std::max(y0 + 1, static_cast<uint32_t>(static_cast<uint64_t>(r + 1) * sh / dh));
		y1 = std::min(y1, sh);
		std::fill(sums.begin(), sums.end(), 0);
		for (uint32_t y = y0; y < y1; y++) {
			const uint8_t *s = src + static_cast<size_t>(y) * src_stride;
			for (uint32_t x = 0; x < dw; x++) {
				uint32_t sum = 0;
				for (uint32_t i = x0[x]; i < x1[x]; i++)
					sum += s[i];
				sums[x] += sum;
			}
		}
		uint8_t *d = dst + static_cast<size_t>(r) * dst_stride;
		for (uint32_t x = 0; x < dw; x++) {
			uint32_t count = (x1[x] - x0[x]) * (y1 - y0);
			d[x] = static_cast<uint8_t>((sums[x] + count / 2) / count);
		}
	}
}

void reverse_rows(uint8_t *plane, uint32_t stride, uint32_t width, uint32_t height)
{
	for (uint32_t r = 0; r < height; r++) {
		uint8_t *row = plane + static_cast<size_t>(r) * stride;
		std::reverse(row, row + width);
	}
}

void swap_rows(uint8_t *plane, uint32_t stride, uint32_t width, uint32_t height)
{
	std::vector<uint8_t> tmp(width);
	for (uint32_t r = 0; r < height / 2; r++) {
		uint8_t *a = plane + static_cast<size_t>(r) * stride;
		uint8_t *b = plane + static_cast<size_t>(height - 1 - r) * stride;
		memcpy(tmp.data(), a, width);
		memcpy(a, b, width);
		memcpy(b, tmp.data(), width);
	}
}

} /* namespace */

/* ---- I420Buffer / I420Pool ------------------------------------------------ */

uint32_t i420_stride(uint32_t width)
{
	return (width + 31) & ~31u;
}

void I420Buffer::beginWrite()
{
	sync_dmabuf(fd, DMA_BUF_SYNC_START | DMA_BUF_SYNC_RW);
}

void I420Buffer::endWrite()
{
	sync_dmabuf(fd, DMA_BUF_SYNC_END | DMA_BUF_SYNC_RW);
}

I420Pool::Shared::~Shared()
{
	for (I420Buffer &b : buffers) {
		if (b.fd >= 0) {
			munmap(b.data, b.size);
			close(b.fd);
		} else {
			free(b.data);
		}
	}
}

I420Pool::~I420Pool()
{
	clear();
}

void I420Pool::clear()
{
	shared_.reset();
}

bool I420Pool::reset(uint32_t width, uint32_t height, unsigned int count)
{
	clear();
	if (!width || !height || !count)
		return true;
	auto shared = std::make_shared<Shared>();
	const uint32_t stride = i420_stride(width);
	const size_t size = static_cast<size_t>(stride) * height + 2 * static_cast<size_t>(stride / 2) * ((height + 1) / 2);

	int heap = open_heap();
	shared->dmabuf = heap >= 0;
	shared->buffers.reserve(count);
	for (unsigned int i = 0; i < count; i++) {
		I420Buffer b;
		b.width = width;
		b.height = height;
		b.stride = stride;
		b.size = size;
		if (shared->dmabuf) {
			dma_heap_allocation_data alloc = {};
			alloc.len = size;
			alloc.fd_flags = O_RDWR | O_CLOEXEC;
			if (ioctl(heap, DMA_HEAP_IOCTL_ALLOC, &alloc) < 0)
				break;
			void *mem = mmap(nullptr, size, PROT_READ | PROT_WRITE, MAP_SHARED, alloc.fd, 0);
			if (mem == MAP_FAILED) {
				close(alloc.fd);
				break;
			}
			b.fd = alloc.fd;
			b.data = static_cast<uint8_t *>(mem);
		} else {
			b.data = static_cast<uint8_t *>(malloc(size));
			if (!b.data)
				break;
		}
		shared->buffers.push_back(b);
	}
	if (heap >= 0)
		close(heap);
	if (shared->buffers.size() != count)
		return false; /* ~Shared releases what was allocated */
	for (I420Buffer &b : shared->buffers)
		shared->idle.push_back(&b);
	shared_ = std::move(shared);
	return true;
}

std::shared_ptr<I420Buffer> I420Pool::acquire()
{
	std::shared_ptr<Shared> shared = shared_;
	if (!shared)
		return nullptr;
	I420Buffer *buffer;
	{
		std::lock_guard<std::mutex> lock(shared->mutex);
		if (shared->idle.empty())
			return nullptr;
		buffer = shared->idle.back();
		shared->idle.pop_back();
	}
	return std::shared_ptr<I420Buffer>(buffer, [shared](I420Buffer *b) {
		std::lock_guard<std::mutex> lock(shared->mutex);
		shared->idle.push_back(b);
	});
}

/* ---- conversions ---------------------------------------------------------- */

void yuyv_to_i420(const uint8_t *src, uint32_t src_stride, I420Buffer &dst, bool full_range)
{
	const uint32_t width = dst.width & ~1u;
	const uint32_t height = dst.height;
	const uint32_t cs = dst.chromaStride();
	for (uint32_t row = 0; row < height; row += 2) {
		const uint8_t *s0 = src + static_cast<size_t>(row) * src_stride;
		const uint8_t *s1 = row + 1 < height ? s0 + src_stride : s0;
		uint8_t *y0 = dst.y() + static_cast<size_t>(row) * dst.stride;
		uint8_t *y1 = row + 1 < height ? y0 + dst.stride : nullptr;
		uint8_t *u = dst.u() + static_cast<size_t>(row / 2) * cs;
		uint8_t *v = dst.v() + static_cast<size_t>(row / 2) * cs;
		uint32_t x = 0;
#ifdef PICAM_HAVE_NEON
		for (; x + 32 <= width; x += 32) {
			uint8x16x4_t a = vld4q_u8(s0 + 2 * x);
			uint8x16x4_t b = vld4q_u8(s1 + 2 * x);
			uint8x16x2_t ya = { { a.val[0], a.val[2] } };
			vst2q_u8(y0 + x, ya);
			if (y1) {
				uint8x16x2_t yb = { { b.val[0], b.val[2] } };
				vst2q_u8(y1 + x, yb);
			}
			vst1q_u8(u + x / 2, vrhaddq_u8(a.val[1], b.val[1]));
			vst1q_u8(v + x / 2, vrhaddq_u8(a.val[3], b.val[3]));
		}
#endif
		for (; x < width; x += 2) {
			const uint8_t *a = s0 + 2 * x;
			const uint8_t *b = s1 + 2 * x;
			y0[x] = a[0];
			y0[x + 1] = a[2];
			if (y1) {
				y1[x] = b[0];
				y1[x + 1] = b[2];
			}
			u[x / 2] = static_cast<uint8_t>((a[1] + b[1] + 1) >> 1);
			v[x / 2] = static_cast<uint8_t>((a[3] + b[3] + 1) >> 1);
		}
	}
	if (full_range)
		return;

	/* video levels (16..235, 16..240) to the full range the rest expects */
	struct Levels {
		uint8_t luma[256], chroma[256];
		Levels()
		{
			for (int i = 0; i < 256; i++) {
				luma[i] = static_cast<uint8_t>(std::clamp(((i - 16) * 255 + 109) / 219, 0, 255));
				chroma[i] = static_cast<uint8_t>(std::clamp(((i - 128) * 255) / 224 + 128, 0, 255));
			}
		}
	};
	/* filled once, also when two cameras deliver their first frame together */
	static const Levels levels;
	for (uint32_t row = 0; row < height; row++) {
		uint8_t *p = dst.y() + static_cast<size_t>(row) * dst.stride;
		for (uint32_t x = 0; x < width; x++)
			p[x] = levels.luma[p[x]];
	}
	for (uint32_t row = 0; row < (height + 1) / 2; row++) {
		uint8_t *pu = dst.u() + static_cast<size_t>(row) * cs;
		uint8_t *pv = dst.v() + static_cast<size_t>(row) * cs;
		for (uint32_t x = 0; x < (width + 1) / 2; x++) {
			pu[x] = levels.chroma[pu[x]];
			pv[x] = levels.chroma[pv[x]];
		}
	}
}

#if defined(__GNUC__) && !defined(__clang__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wclobbered"
#endif

bool mjpeg_to_i420(const uint8_t *data, size_t size, I420Buffer &dst, std::string &error)
{
	/* everything libjpeg and the loops below modify lives on the heap, so
	 * it is well defined after a longjmp() out of the library */
	struct State {
		jpeg_decompress_struct cinfo;
		ErrorManager jerr;
		std::vector<uint8_t> scratch;
		std::vector<uint8_t> line[2];
	};
	std::unique_ptr<State> state(new State());
	jpeg_decompress_struct &cinfo = state->cinfo;
	ErrorManager &jerr = state->jerr;

	cinfo.err = jpeg_std_error(&jerr.pub);
	jerr.pub.error_exit = on_error;
	jerr.pub.output_message = on_message;
	if (setjmp(jerr.jump)) {
		error = std::string("JPEG decoder: ") + jerr.message;
		jpeg_destroy_decompress(&cinfo);
		return false;
	}
	jpeg_create_decompress(&cinfo);
	jpeg_mem_src(&cinfo, const_cast<unsigned char *>(data), size);
	if (jpeg_read_header(&cinfo, TRUE) != JPEG_HEADER_OK) {
		error = "JPEG decoder: no image header";
		jpeg_destroy_decompress(&cinfo);
		return false;
	}
	if (cinfo.image_width != dst.width || cinfo.image_height != dst.height) {
		error = "JPEG decoder: the frame is " + std::to_string(cinfo.image_width) + "x" +
			std::to_string(cinfo.image_height) + ", expected " + std::to_string(dst.width) + "x" +
			std::to_string(dst.height);
		jpeg_destroy_decompress(&cinfo);
		return false;
	}

	const uint32_t width = dst.width;
	const uint32_t height = dst.height;
	const uint32_t c_width = (width + 1) / 2;
	const uint32_t c_height = (height + 1) / 2;
	const uint32_t ys = dst.stride;
	const uint32_t cs = dst.chromaStride();

	const bool ycc = cinfo.jpeg_color_space == JCS_YCbCr && cinfo.num_components == 3;
	const int v_luma = ycc ? cinfo.comp_info[0].v_samp_factor : 0;
	const bool raw = ycc && cinfo.comp_info[0].h_samp_factor == 2 && (v_luma == 1 || v_luma == 2) &&
			 cinfo.comp_info[1].h_samp_factor == 1 && cinfo.comp_info[1].v_samp_factor == 1 &&
			 cinfo.comp_info[2].h_samp_factor == 1 && cinfo.comp_info[2].v_samp_factor == 1;

	if (raw) {
		/*
		 * 4:2:2 (what webcams send) or 4:2:0: the planes are read as they
		 * are stored, luma straight into the destination.
		 */
		cinfo.raw_data_out = TRUE;
		cinfo.do_fancy_upsampling = FALSE;
		jpeg_start_decompress(&cinfo);
		const int lines = v_luma * DCTSIZE;
		/* one spare row for padding, 2 x 8 chroma rows for 4:2:2 */
		state->scratch.resize(static_cast<size_t>(ys) * (1 + 2 * DCTSIZE));
		uint8_t *dummy = state->scratch.data();
		uint8_t *tmp_u = dummy + ys;
		uint8_t *tmp_v = tmp_u + static_cast<size_t>(cs) * DCTSIZE;
		JSAMPROW y_rows[2 * DCTSIZE], u_rows[DCTSIZE], v_rows[DCTSIZE];
		while (cinfo.output_scanline < cinfo.output_height) {
			const uint32_t base = cinfo.output_scanline;
			for (int i = 0; i < lines; i++) {
				uint32_t r = base + i;
				y_rows[i] = r < height ? dst.y() + static_cast<size_t>(r) * ys : dummy;
			}
			for (int i = 0; i < DCTSIZE; i++) {
				if (v_luma == 2) {
					uint32_t r = base / 2 + i;
					u_rows[i] = r < c_height ? dst.u() + static_cast<size_t>(r) * cs : dummy;
					v_rows[i] = r < c_height ? dst.v() + static_cast<size_t>(r) * cs : dummy;
				} else {
					u_rows[i] = tmp_u + static_cast<size_t>(i) * cs;
					v_rows[i] = tmp_v + static_cast<size_t>(i) * cs;
				}
			}
			JSAMPARRAY planes[3] = { y_rows, u_rows, v_rows };
			jpeg_read_raw_data(&cinfo, planes, lines);
			if (v_luma == 1) {
				for (int i = 0; i < DCTSIZE; i += 2) {
					uint32_t r = (base + i) / 2;
					if (base + i >= height)
						break;
					int second = base + i + 1 < height ? i + 1 : i;
					average_rows(u_rows[i], u_rows[second], dst.u() + static_cast<size_t>(r) * cs, c_width);
					average_rows(v_rows[i], v_rows[second], dst.v() + static_cast<size_t>(r) * cs, c_width);
				}
			}
		}
	} else {
		/* any other layout: decoded line by line, chroma averaged 2x2 */
		const bool grey = cinfo.jpeg_color_space == JCS_GRAYSCALE;
		cinfo.out_color_space = grey ? JCS_GRAYSCALE : JCS_YCbCr;
		jpeg_start_decompress(&cinfo);
		const int n = cinfo.output_components;
		state->line[0].resize(static_cast<size_t>(width) * n);
		state->line[1].resize(static_cast<size_t>(width) * n);
		if (grey) {
			memset(dst.u(), 128, static_cast<size_t>(cs) * c_height);
			memset(dst.v(), 128, static_cast<size_t>(cs) * c_height);
		}
		while (cinfo.output_scanline < cinfo.output_height) {
			const uint32_t r = cinfo.output_scanline;
			JSAMPROW row = state->line[r & 1].data();
			jpeg_read_scanlines(&cinfo, &row, 1);
			uint8_t *y = dst.y() + static_cast<size_t>(r) * ys;
			for (uint32_t x = 0; x < width; x++)
				y[x] = row[static_cast<size_t>(x) * n];
			const bool last = r + 1 == height;
			if (grey || n < 3 || (!(r & 1) && !last))
				continue;
			/* the row above, or this one again for a single last row */
			const uint8_t *a = state->line[0].data();
			const uint8_t *b = row;
			uint8_t *u = dst.u() + static_cast<size_t>(r / 2) * cs;
			uint8_t *v = dst.v() + static_cast<size_t>(r / 2) * cs;
			for (uint32_t x = 0; x < c_width; x++) {
				uint32_t x0 = 2 * x, x1 = std::min(2 * x + 1, width - 1);
				u[x] = static_cast<uint8_t>((a[x0 * n + 1] + a[x1 * n + 1] + b[x0 * n + 1] + b[x1 * n + 1] + 2) >> 2);
				v[x] = static_cast<uint8_t>((a[x0 * n + 2] + a[x1 * n + 2] + b[x0 * n + 2] + b[x1 * n + 2] + 2) >> 2);
			}
		}
	}

	jpeg_finish_decompress(&cinfo);
	jpeg_destroy_decompress(&cinfo);
	return true;
}

#if defined(__GNUC__) && !defined(__clang__)
#pragma GCC diagnostic pop
#endif

void flip_i420(I420Buffer &b, bool hflip, bool vflip)
{
	const uint32_t cw = (b.width + 1) / 2, ch = (b.height + 1) / 2;
	if (hflip) {
		reverse_rows(b.y(), b.stride, b.width, b.height);
		reverse_rows(b.u(), b.chromaStride(), cw, ch);
		reverse_rows(b.v(), b.chromaStride(), cw, ch);
	}
	if (vflip) {
		swap_rows(b.y(), b.stride, b.width, b.height);
		swap_rows(b.u(), b.chromaStride(), cw, ch);
		swap_rows(b.v(), b.chromaStride(), cw, ch);
	}
}

void halve_i420(const uint8_t *y, const uint8_t *u, const uint8_t *v, uint32_t stride, I420Buffer &dst)
{
	const uint32_t w = dst.width, h = dst.height;
	scale_plane(y, stride, 2 * w, 2 * h, dst.y(), dst.stride, w, h);
	scale_plane(u, stride / 2, w, h, dst.u(), dst.chromaStride(), w / 2, h / 2);
	scale_plane(v, stride / 2, w, h, dst.v(), dst.chromaStride(), w / 2, h / 2);
}

void scale_i420(const I420Buffer &src, I420Buffer &dst)
{
	/* the centre of the source with the aspect ratio of the destination */
	uint32_t cw = src.width, ch = src.height;
	if (static_cast<uint64_t>(src.width) * dst.height > static_cast<uint64_t>(src.height) * dst.width)
		cw = static_cast<uint32_t>(static_cast<uint64_t>(src.height) * dst.width / dst.height);
	else
		ch = static_cast<uint32_t>(static_cast<uint64_t>(src.width) * dst.height / dst.width);
	cw = std::max(2u, cw & ~1u);
	ch = std::max(2u, ch & ~1u);
	const uint32_t x0 = ((src.width - cw) / 2) & ~1u;
	const uint32_t y0 = ((src.height - ch) / 2) & ~1u;

	scale_plane(src.y() + static_cast<size_t>(y0) * src.stride + x0, src.stride, cw, ch, dst.y(), dst.stride,
		    dst.width, dst.height);
	const uint32_t scs = src.chromaStride(), dcs = dst.chromaStride();
	const uint32_t dcw = (dst.width + 1) / 2, dch = (dst.height + 1) / 2;
	scale_plane(src.u() + static_cast<size_t>(y0 / 2) * scs + x0 / 2, scs, cw / 2, ch / 2, dst.u(), dcs, dcw, dch);
	scale_plane(src.v() + static_cast<size_t>(y0 / 2) * scs + x0 / 2, scs, cw / 2, ch / 2, dst.v(), dcs, dcw, dch);
}

} /* namespace picam */
