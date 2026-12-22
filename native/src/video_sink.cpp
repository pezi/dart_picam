/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * video_sink.cpp - raw H.264 file and minimal MP4 muxer.
 */
#include "video_sink.hpp"

#include <algorithm>
#include <cerrno>
#include <cmath>
#include <cstring>

namespace picam {

namespace {

std::string errno_message(const std::string &what)
{
	return what + ": " + std::strerror(errno);
}

/* Serialises big endian MP4 boxes into a byte vector. */
class BoxWriter
{
public:
	explicit BoxWriter(std::vector<uint8_t> &out) : out_(out) {}

	size_t begin(const char *type)
	{
		size_t pos = out_.size();
		u32(0);
		out_.insert(out_.end(), type, type + 4);
		return pos;
	}
	/* Box with version and flags. */
	size_t beginFull(const char *type, uint8_t version, uint32_t flags)
	{
		size_t pos = begin(type);
		u32((static_cast<uint32_t>(version) << 24) | (flags & 0xFFFFFF));
		return pos;
	}
	void end(size_t pos)
	{
		uint32_t size = static_cast<uint32_t>(out_.size() - pos);
		out_[pos] = size >> 24;
		out_[pos + 1] = size >> 16;
		out_[pos + 2] = size >> 8;
		out_[pos + 3] = size;
	}
	void u8(uint8_t v) { out_.push_back(v); }
	void u16(uint16_t v)
	{
		out_.push_back(v >> 8);
		out_.push_back(v & 0xFF);
	}
	void u32(uint32_t v)
	{
		out_.push_back(v >> 24);
		out_.push_back(v >> 16);
		out_.push_back(v >> 8);
		out_.push_back(v);
	}
	void u64(uint64_t v)
	{
		u32(static_cast<uint32_t>(v >> 32));
		u32(static_cast<uint32_t>(v));
	}
	/* A time or duration: 64 bit in a version 1 box, else 32 bit. */
	void time(uint8_t version, uint64_t v)
	{
		if (version)
			u64(v);
		else
			u32(static_cast<uint32_t>(v));
	}
	void zeros(size_t n) { out_.insert(out_.end(), n, 0); }
	void bytes(const uint8_t *p, size_t n) { out_.insert(out_.end(), p, p + n); }
	void matrix()
	{
		static const uint32_t m[9] = { 0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000 };
		for (uint32_t v : m)
			u32(v);
	}

private:
	std::vector<uint8_t> &out_;
};

const uint32_t kTimescale = 90000;
const uint32_t kAudioTimescale = 48000;

/* Box version for a duration: 32 bits hold 13 hours at 90 kHz. */
uint8_t version_for(uint64_t duration)
{
	return duration > UINT32_MAX ? 1 : 0;
}

int64_t to_timescale(int64_t us)
{
	return us * 9 / 100;
}

} /* namespace */

std::vector<NalUnit> split_annexb(const uint8_t *data, size_t size)
{
	std::vector<NalUnit> nals;
	size_t i = 0;
	size_t start = SIZE_MAX;
	while (i + 3 <= size) {
		if (data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1) {
			if (start != SIZE_MAX) {
				size_t end = i;
				/* a 4 byte start code leaves one zero behind */
				while (end > start && data[end - 1] == 0)
					end--;
				if (end > start)
					nals.push_back({ data + start, end - start });
			}
			start = i + 3;
			i += 3;
		} else {
			i++;
		}
	}
	if (start != SIZE_MAX && start < size)
		nals.push_back({ data + start, size - start });
	return nals;
}

/* ---- RawFileSink --------------------------------------------------------- */

RawFileSink::~RawFileSink()
{
	if (file_)
		fclose(file_);
}

bool RawFileSink::open(const std::string &path)
{
	has_picture_ = false;
	bytes_ = 0;
	error_.clear();
	file_ = fopen(path.c_str(), "wb");
	if (!file_) {
		error_ = errno_message("cannot create " + path);
		return false;
	}
	return true;
}

bool RawFileSink::write(const uint8_t *data, size_t size, int64_t, bool)
{
	if (!file_)
		return false;
	if (fwrite(data, 1, size, file_) != size) {
		error_ = errno_message("write failed");
		return false;
	}
	/* The encoder can send the parameter sets in a buffer of their own.
	 * Only the first slice of a picture starts with first_mb_in_slice = 0
	 * (a single 1 bit). Stop inspecting buffers once we have seen one. */
	if (!has_picture_) {
		for (const NalUnit &nal : split_annexb(data, size)) {
			if ((nal.type() == 1 || nal.type() == 5) && nal.size > 1 && (nal.data[1] & 0x80)) {
				has_picture_ = true;
				break;
			}
		}
	}
	bytes_ += size;
	return true;
}

bool RawFileSink::finish()
{
	if (!file_)
		return false;
	int ret = fclose(file_);
	file_ = nullptr;
	if (ret != 0) {
		error_ = errno_message("close failed");
		return false;
	}
	/* as for an MP4 file: a recording without a single frame is not one */
	if (error_.empty() && !has_picture_)
		error_ = "no video data was recorded";
	return error_.empty();
}

/* ---- Mp4Sink ------------------------------------------------------------- */

Mp4Sink::Mp4Sink(uint32_t width, uint32_t height, double fps)
	: width_(width), height_(height), fps_(fps > 0 ? fps : 30.0)
{
}

Mp4Sink::~Mp4Sink()
{
	if (file_)
		fclose(file_);
}

bool Mp4Sink::put(const void *data, size_t size)
{
	if (fwrite(data, 1, size, file_) != size) {
		error_ = errno_message("write failed");
		return false;
	}
	pos_ += size;
	bytes_ += size;
	return true;
}

bool Mp4Sink::open(const std::string &path)
{
	file_ = fopen(path.c_str(), "wb");
	if (!file_) {
		error_ = errno_message("cannot create " + path);
		return false;
	}
	std::vector<uint8_t> head;
	BoxWriter w(head);
	size_t ftyp = w.begin("ftyp");
	w.bytes(reinterpret_cast<const uint8_t *>("isom"), 4);
	w.u32(0x200);
	w.bytes(reinterpret_cast<const uint8_t *>("isomiso2avc1mp41"), 16);
	w.end(ftyp);
	mdat_header_pos_ = head.size();
	/* size 1 announces a 64-bit size after the type */
	w.u32(1);
	w.bytes(reinterpret_cast<const uint8_t *>("mdat"), 4);
	w.u64(0);
	return put(head.data(), head.size());
}

void Mp4Sink::enableAudio(int channels, int pre_skip)
{
	audio_ = true;
	audio_channels_ = channels;
	audio_pre_skip_ = pre_skip;
}

bool Mp4Sink::writeAudio(const uint8_t *data, size_t size, uint32_t samples)
{
	std::lock_guard<std::mutex> lock(mutex_);
	if (!file_ || !audio_ || !error_.empty())
		return false;
	AudioSample s;
	s.offset = pos_;
	s.size = static_cast<uint32_t>(size);
	s.samples = samples;
	if (!put(data, size))
		return false;
	audio_samples_.push_back(s);
	return true;
}

bool Mp4Sink::write(const uint8_t *data, size_t size, int64_t timestamp_us, bool keyframe)
{
	std::lock_guard<std::mutex> lock(mutex_);
	if (!file_)
		return false;
	if (!error_.empty())
		return false;

	scratch_.clear();
	bool has_idr = false;
	bool has_slice = false;
	for (const NalUnit &nal : split_annexb(data, size)) {
		switch (nal.type()) {
		case 7: /* SPS */
			if (sps_.empty())
				sps_.assign(nal.data, nal.data + nal.size);
			continue;
		case 8: /* PPS */
			if (pps_.empty())
				pps_.assign(nal.data, nal.data + nal.size);
			continue;
		case 9: /* access unit delimiter */
			continue;
		case 5:
			has_idr = true;
			[[fallthrough]];
		case 1:
			has_slice = true;
			break;
		default:
			break;
		}
		uint32_t n = static_cast<uint32_t>(nal.size);
		const uint8_t len[4] = { static_cast<uint8_t>(n >> 24), static_cast<uint8_t>(n >> 16),
					 static_cast<uint8_t>(n >> 8), static_cast<uint8_t>(n) };
		scratch_.insert(scratch_.end(), len, len + 4);
		scratch_.insert(scratch_.end(), nal.data, nal.data + nal.size);
	}
	if (!has_slice)
		return true; /* parameter sets only */

	Sample s;
	s.offset = pos_;
	s.size = static_cast<uint32_t>(scratch_.size());
	s.timestamp_us = timestamp_us;
	s.keyframe = keyframe || has_idr;
	if (!put(scratch_.data(), scratch_.size()))
		return false;
	samples_.push_back(s);
	return true;
}

std::vector<uint8_t> Mp4Sink::buildMoov() const
{
	/* sample durations from the timestamp differences */
	std::vector<uint32_t> deltas(samples_.size());
	uint32_t nominal = static_cast<uint32_t>(std::lround(kTimescale / fps_));
	for (size_t i = 0; i + 1 < samples_.size(); i++) {
		int64_t d = to_timescale(samples_[i + 1].timestamp_us - samples_[0].timestamp_us) -
			    to_timescale(samples_[i].timestamp_us - samples_[0].timestamp_us);
		deltas[i] = static_cast<uint32_t>(std::clamp<int64_t>(d, 1, UINT32_MAX));
	}
	if (!deltas.empty())
		deltas.back() = deltas.size() > 1 ? deltas[deltas.size() - 2] : nominal;
	uint64_t video_duration = 0;
	for (uint32_t d : deltas)
		video_duration += d;

	/* the sound track counts in samples (48 kHz) */
	uint64_t audio_total = 0;
	for (const AudioSample &s : audio_samples_)
		audio_total += s.samples;
	bool with_audio = audio_ && !audio_samples_.empty();
	uint64_t audio_pre_skip = std::min<uint64_t>(audio_pre_skip_, audio_total);
	uint64_t audio_duration = (audio_total - audio_pre_skip) * kTimescale / kAudioTimescale;
	uint64_t duration = with_audio ? std::max(video_duration, audio_duration) : video_duration;

	std::vector<uint8_t> out;
	BoxWriter w(out);
	size_t moov = w.begin("moov");

	uint8_t version = version_for(duration);
	size_t mvhd = w.beginFull("mvhd", version, 0);
	w.time(version, 0); /* creation time */
	w.time(version, 0); /* modification time */
	w.u32(kTimescale);
	w.time(version, duration);
	w.u32(0x00010000); /* rate 1.0 */
	w.u16(0x0100);     /* volume 1.0 */
	w.zeros(10);
	w.matrix();
	w.zeros(24);
	w.u32(with_audio ? 3 : 2); /* next track id */
	w.end(mvhd);

	size_t trak = w.begin("trak");

	version = version_for(video_duration);
	size_t tkhd = w.beginFull("tkhd", version, 3); /* enabled, in movie */
	w.time(version, 0);
	w.time(version, 0);
	w.u32(1); /* track id */
	w.u32(0);
	w.time(version, video_duration);
	w.zeros(8);
	w.u16(0); /* layer */
	w.u16(0); /* alternate group */
	w.u16(0); /* volume */
	w.u16(0);
	w.matrix();
	w.u32(width_ << 16);
	w.u32(height_ << 16);
	w.end(tkhd);

	size_t mdia = w.begin("mdia");

	size_t mdhd = w.beginFull("mdhd", version, 0);
	w.time(version, 0);
	w.time(version, 0);
	w.u32(kTimescale);
	w.time(version, video_duration);
	w.u16(0x55C4); /* language: und */
	w.u16(0);
	w.end(mdhd);

	size_t hdlr = w.beginFull("hdlr", 0, 0);
	w.u32(0);
	w.bytes(reinterpret_cast<const uint8_t *>("vide"), 4);
	w.zeros(12);
	w.bytes(reinterpret_cast<const uint8_t *>("VideoHandler"), 13);
	w.end(hdlr);

	size_t minf = w.begin("minf");

	size_t vmhd = w.beginFull("vmhd", 0, 1);
	w.zeros(8);
	w.end(vmhd);

	size_t dinf = w.begin("dinf");
	size_t dref = w.beginFull("dref", 0, 0);
	w.u32(1);
	size_t url = w.beginFull("url ", 0, 1); /* media is in this file */
	w.end(url);
	w.end(dref);
	w.end(dinf);

	size_t stbl = w.begin("stbl");

	size_t stsd = w.beginFull("stsd", 0, 0);
	w.u32(1);
	size_t avc1 = w.begin("avc1");
	w.zeros(6);
	w.u16(1); /* data reference index */
	w.zeros(16);
	w.u16(static_cast<uint16_t>(width_));
	w.u16(static_cast<uint16_t>(height_));
	w.u32(0x00480000); /* 72 dpi */
	w.u32(0x00480000);
	w.u32(0);
	w.u16(1);    /* frames per sample */
	w.zeros(32); /* compressor name */
	w.u16(0x0018);
	w.u16(0xFFFF);
	size_t avcc = w.begin("avcC");
	w.u8(1);
	w.u8(sps_.size() > 1 ? sps_[1] : 0);
	w.u8(sps_.size() > 2 ? sps_[2] : 0);
	w.u8(sps_.size() > 3 ? sps_[3] : 0);
	w.u8(0xFF); /* 4 byte NAL lengths */
	w.u8(0xE1); /* one SPS */
	w.u16(static_cast<uint16_t>(sps_.size()));
	w.bytes(sps_.data(), sps_.size());
	w.u8(1); /* one PPS */
	w.u16(static_cast<uint16_t>(pps_.size()));
	w.bytes(pps_.data(), pps_.size());
	uint8_t profile = sps_.size() > 1 ? sps_[1] : 0;
	if (profile == 100 || profile == 110 || profile == 122 || profile == 144) {
		w.u8(0xFC | 1); /* chroma format 4:2:0 */
		w.u8(0xF8);     /* 8 bit luma */
		w.u8(0xF8);     /* 8 bit chroma */
		w.u8(0);        /* no SPS extensions */
	}
	w.end(avcc);
	w.end(avc1);
	w.end(stsd);

	size_t stts = w.beginFull("stts", 0, 0);
	size_t count_pos = out.size();
	w.u32(0);
	uint32_t runs = 0;
	for (size_t i = 0; i < deltas.size();) {
		size_t j = i;
		while (j < deltas.size() && deltas[j] == deltas[i])
			j++;
		w.u32(static_cast<uint32_t>(j - i));
		w.u32(deltas[i]);
		runs++;
		i = j;
	}
	out[count_pos] = runs >> 24;
	out[count_pos + 1] = runs >> 16;
	out[count_pos + 2] = runs >> 8;
	out[count_pos + 3] = runs;
	w.end(stts);

	size_t stss = w.beginFull("stss", 0, 0);
	uint32_t keys = 0;
	for (const Sample &s : samples_)
		keys += s.keyframe ? 1 : 0;
	w.u32(keys);
	for (size_t i = 0; i < samples_.size(); i++)
		if (samples_[i].keyframe)
			w.u32(static_cast<uint32_t>(i + 1));
	w.end(stss);

	size_t stsc = w.beginFull("stsc", 0, 0);
	w.u32(1);
	w.u32(1); /* first chunk */
	w.u32(1); /* samples per chunk */
	w.u32(1); /* sample description */
	w.end(stsc);

	size_t stsz = w.beginFull("stsz", 0, 0);
	w.u32(0);
	w.u32(static_cast<uint32_t>(samples_.size()));
	for (const Sample &s : samples_)
		w.u32(s.size);
	w.end(stsz);

	size_t co64 = w.beginFull("co64", 0, 0);
	w.u32(static_cast<uint32_t>(samples_.size()));
	for (const Sample &s : samples_)
		w.u64(s.offset);
	w.end(co64);

	w.end(stbl);
	w.end(minf);
	w.end(mdia);
	w.end(trak);

	if (with_audio) {
		size_t atrak = w.begin("trak");

		version = version_for(audio_duration);
		size_t atkhd = w.beginFull("tkhd", version, 3);
		w.time(version, 0);
		w.time(version, 0);
		w.u32(2); /* track id */
		w.u32(0);
		w.time(version, audio_duration);
		w.zeros(8);
		w.u16(0);      /* layer */
		w.u16(0);      /* alternate group */
		w.u16(0x0100); /* volume 1.0 */
		w.u16(0);
		w.matrix();
		w.u32(0);
		w.u32(0);
		w.end(atkhd);

		/* skips the samples the decoder needs to settle (Opus pre-skip) */
		size_t edts = w.begin("edts");
		size_t elst = w.beginFull("elst", version, 0);
		w.u32(1);
		w.time(version, audio_duration);
		w.time(version, audio_pre_skip); /* media time */
		w.u32(0x00010000);               /* rate 1.0 */
		w.end(elst);
		w.end(edts);

		size_t amdia = w.begin("mdia");

		version = version_for(audio_total);
		size_t amdhd = w.beginFull("mdhd", version, 0);
		w.time(version, 0);
		w.time(version, 0);
		w.u32(kAudioTimescale);
		w.time(version, audio_total);
		w.u16(0x55C4);
		w.u16(0);
		w.end(amdhd);

		size_t ahdlr = w.beginFull("hdlr", 0, 0);
		w.u32(0);
		w.bytes(reinterpret_cast<const uint8_t *>("soun"), 4);
		w.zeros(12);
		w.bytes(reinterpret_cast<const uint8_t *>("SoundHandler"), 13);
		w.end(ahdlr);

		size_t aminf = w.begin("minf");

		size_t smhd = w.beginFull("smhd", 0, 0);
		w.u16(0); /* balance */
		w.u16(0);
		w.end(smhd);

		size_t adinf = w.begin("dinf");
		size_t adref = w.beginFull("dref", 0, 0);
		w.u32(1);
		size_t aurl = w.beginFull("url ", 0, 1);
		w.end(aurl);
		w.end(adref);
		w.end(adinf);

		size_t astbl = w.begin("stbl");

		size_t astsd = w.beginFull("stsd", 0, 0);
		w.u32(1);
		size_t opus = w.begin("Opus");
		w.zeros(6);
		w.u16(1); /* data reference index */
		w.zeros(8);
		w.u16(static_cast<uint16_t>(audio_channels_));
		w.u16(16); /* sample size */
		w.u16(0);
		w.u16(0);
		w.u32(kAudioTimescale << 16);
		size_t dops = w.begin("dOps");
		w.u8(0); /* version */
		w.u8(static_cast<uint8_t>(audio_channels_));
		w.u16(static_cast<uint16_t>(audio_pre_skip_));
		w.u32(kAudioTimescale); /* rate of the original signal */
		w.u16(0);               /* output gain */
		w.u8(0);                /* channel mapping family: mono or stereo */
		w.end(dops);
		w.end(opus);
		w.end(astsd);

		size_t astts = w.beginFull("stts", 0, 0);
		size_t acount_pos = out.size();
		w.u32(0);
		uint32_t aruns = 0;
		for (size_t i = 0; i < audio_samples_.size();) {
			size_t j = i;
			while (j < audio_samples_.size() && audio_samples_[j].samples == audio_samples_[i].samples)
				j++;
			w.u32(static_cast<uint32_t>(j - i));
			w.u32(audio_samples_[i].samples);
			aruns++;
			i = j;
		}
		out[acount_pos] = aruns >> 24;
		out[acount_pos + 1] = aruns >> 16;
		out[acount_pos + 2] = aruns >> 8;
		out[acount_pos + 3] = aruns;
		w.end(astts);

		size_t astsc = w.beginFull("stsc", 0, 0);
		w.u32(1);
		w.u32(1);
		w.u32(1);
		w.u32(1);
		w.end(astsc);

		size_t astsz = w.beginFull("stsz", 0, 0);
		w.u32(0);
		w.u32(static_cast<uint32_t>(audio_samples_.size()));
		for (const AudioSample &s : audio_samples_)
			w.u32(s.size);
		w.end(astsz);

		size_t aco64 = w.beginFull("co64", 0, 0);
		w.u32(static_cast<uint32_t>(audio_samples_.size()));
		for (const AudioSample &s : audio_samples_)
			w.u64(s.offset);
		w.end(aco64);

		w.end(astbl);
		w.end(aminf);
		w.end(amdia);
		w.end(atrak);
	}

	w.end(moov);
	return out;
}

bool Mp4Sink::finish()
{
	std::lock_guard<std::mutex> lock(mutex_);
	if (!file_)
		return false;
	bool ok = error_.empty();
	if (ok && (sps_.empty() || pps_.empty() || samples_.empty())) {
		error_ = "no video data was recorded";
		ok = false;
	}
	if (ok) {
		uint64_t mdat_size = pos_ - mdat_header_pos_;
		std::vector<uint8_t> moov = buildMoov();
		ok = put(moov.data(), moov.size());
		if (ok) {
			uint8_t be[8];
			for (int i = 0; i < 8; i++)
				be[i] = static_cast<uint8_t>(mdat_size >> (56 - 8 * i));
			if (fseek(file_, static_cast<long>(mdat_header_pos_ + 8), SEEK_SET) != 0 ||
			    fwrite(be, 1, 8, file_) != 8) {
				error_ = errno_message("cannot finalise file");
				ok = false;
			}
		}
	}
	if (fclose(file_) != 0 && ok) {
		error_ = errno_message("close failed");
		ok = false;
	}
	file_ = nullptr;
	return ok;
}

} /* namespace picam */
