/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * json.hpp - minimal JSON writer.
 */
#pragma once

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <string>

namespace picam {

class JsonWriter
{
public:
	const std::string &str() const { return out_; }

	void beginObject()
	{
		comma();
		out_ += '{';
		first_ = true;
	}
	void endObject()
	{
		out_ += '}';
		first_ = false;
	}
	void beginArray()
	{
		comma();
		out_ += '[';
		first_ = true;
	}
	void endArray()
	{
		out_ += ']';
		first_ = false;
	}
	void key(const std::string &k)
	{
		comma();
		quote(k);
		out_ += ':';
		first_ = true; /* the value follows without a comma */
	}
	void value(const std::string &v)
	{
		comma();
		quote(v);
	}
	void value(const char *v) { value(std::string(v)); }
	void value(bool v)
	{
		comma();
		out_ += v ? "true" : "false";
	}
	void value(int64_t v)
	{
		comma();
		out_ += std::to_string(v);
	}
	void value(int v) { value(static_cast<int64_t>(v)); }
	void value(unsigned int v) { value(static_cast<int64_t>(v)); }
	void value(double v)
	{
		comma();
		if (!std::isfinite(v)) {
			out_ += "null";
			return;
		}
		char buf[40];
		snprintf(buf, sizeof(buf), "%.9g", v);
		out_ += buf;
	}
	void null()
	{
		comma();
		out_ += "null";
	}

private:
	void comma()
	{
		if (!first_)
			out_ += ',';
		first_ = false;
	}
	void quote(const std::string &s)
	{
		out_ += '"';
		for (unsigned char c : s) {
			switch (c) {
			case '"':
				out_ += "\\\"";
				break;
			case '\\':
				out_ += "\\\\";
				break;
			case '\n':
				out_ += "\\n";
				break;
			case '\r':
				out_ += "\\r";
				break;
			case '\t':
				out_ += "\\t";
				break;
			default:
				if (c < 0x20) {
					char buf[8];
					snprintf(buf, sizeof(buf), "\\u%04x", c);
					out_ += buf;
				} else {
					out_ += static_cast<char>(c);
				}
			}
		}
		out_ += '"';
	}

	std::string out_;
	bool first_ = true;
};

} /* namespace picam */
