// Shared setup for the in-process gdsdecomp harnesses.
//
// gdsdecomp is a Godot module, so its classes only work inside an initialised engine. Each harness
// is the Godot template binary with Godot's own main() object replaced by libFuzzer's: this
// LLVMFuzzerInitialize does what platform/linuxbsd/godot_linuxbsd.cpp:main does up to
// Main::setup() (headless display/audio, a minimal project dir shipped next to the binary), once.
// Per input, the input is written to a per-process scratch file under $TMPDIR (the module's loaders
// take paths) and the module's public entry point is called on it.
#pragma once

#include "main/main.h"
#include "platform/linuxbsd/os_linuxbsd.h"

#include <climits>
#include <clocale>
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>
#include <unistd.h>

static std::string gdre_fuzz_tmp(const char *p_suffix) {
	const char *t = getenv("TMPDIR");
	std::string dir = (t && *t) ? t : "/tmp";
	return dir + "/gdre_fuzz_" + std::to_string(getpid()) + p_suffix;
}

static bool gdre_fuzz_write(const std::string &p_path, const uint8_t *p_data, size_t p_size) {
	FILE *f = fopen(p_path.c_str(), "wb");
	if (!f) {
		return false;
	}
	if (p_size) {
		fwrite(p_data, 1, p_size, f);
	}
	fclose(f);
	return true;
}

static void gdre_fuzz_init_engine() {
	static OS_LinuxBSD *os = nullptr;
	if (os) {
		return;
	}
	os = new OS_LinuxBSD();
	setlocale(LC_CTYPE, "");
	char exe[PATH_MAX] = {};
	ssize_t n = readlink("/proc/self/exe", exe, sizeof(exe) - 1);
	std::string dir = n > 0 ? std::string(exe, n) : std::string(".");
	dir = dir.substr(0, dir.find_last_of('/'));
	static std::string proj = dir + "/fuzzproj";
	static char a0[] = "--headless", a1[] = "--path", a3[] = "--quiet";
	char *args[] = { a0, a1, (char *)proj.c_str(), a3, nullptr };
	Error err = Main::setup(exe, 4, args);
	if (err != OK) {
		fprintf(stderr, "gdre_fuzz: Main::setup failed (%d)\n", (int)err);
		abort();
	}
}
