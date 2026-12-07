// Compiled GDScript bytecode (.gdc) -> source, through GDScriptDecomp (the --decompile CLI path).
// The first input byte picks one of the decompiler's known bytecode revisions
// (GDScriptDecompVersion::get_decomp_versions(), what --bytecode=<ver> selects from); the rest is the .gdc
// buffer handed to test_bytecode() and decompile_buffer(). Reaches bytecode/bytecode_base.cpp, the
// v1/v2 tokenizer buffers and variant_decoder_compat.
#include "gdre_fuzz_common.h"
#include "modules/gdsdecomp/bytecode/bytecode_base.h"
#include "modules/gdsdecomp/bytecode/bytecode_versions.h"

static Vector<int> commits;

extern "C" int LLVMFuzzerInitialize(int *, char ***) {
	gdre_fuzz_init_engine();
	for (auto &v : GDScriptDecompVersion::get_decomp_versions()) {
		commits.push_back(v.commit);
	}
	return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	if (size < 1 || commits.is_empty()) {
		return -1;
	}
	Ref<GDScriptDecomp> decomp = GDScriptDecomp::create_decomp_for_commit(commits[data[0] % commits.size()]);
	if (decomp.is_null()) {
		return 0;
	}
	Vector<uint8_t> buf;
	buf.resize(size - 1);
	if (size > 1) {
		memcpy(buf.ptrw(), data + 1, size - 1);
	}
	decomp->test_bytecode(buf);
	decomp->decompile_buffer(buf);
	return 0;
}
