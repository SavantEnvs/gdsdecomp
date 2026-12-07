// Text resource (.tres/.tscn, format 1-4) -> binary resource, through the module's public converter
// ResourceCompatLoader::to_binary (the --txt-to-bin CLI path). Reaches compat/resource_compat_text.cpp,
// the compat variant parser and the binary writer in compat/resource_compat_binary.cpp.
#include "gdre_fuzz_common.h"
#include "modules/gdsdecomp/compat/resource_loader_compat.h"

static std::string in_path, out_path;

extern "C" int LLVMFuzzerInitialize(int *, char ***) {
	gdre_fuzz_init_engine();
	in_path = gdre_fuzz_tmp(".tres");
	out_path = gdre_fuzz_tmp("_out.res");
	return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	if (!gdre_fuzz_write(in_path, data, size)) {
		return 0;
	}
	ResourceCompatLoader::to_binary(String::utf8(in_path.c_str()), String::utf8(out_path.c_str()));
	unlink(out_path.c_str());
	return 0;
}
