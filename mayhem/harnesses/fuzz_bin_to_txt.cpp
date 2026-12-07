// Binary resource (.res/.scn, Godot 2-4 formats) -> text resource, through the module's public
// converter ResourceCompatLoader::to_text (the --bin-to-txt CLI path). Reaches
// compat/resource_compat_binary.cpp, variant_decoder_compat.cpp and the text saver.
#include "gdre_fuzz_common.h"
#include "modules/gdsdecomp/compat/resource_loader_compat.h"

static std::string in_path, out_path;

extern "C" int LLVMFuzzerInitialize(int *, char ***) {
	gdre_fuzz_init_engine();
	in_path = gdre_fuzz_tmp(".res");
	out_path = gdre_fuzz_tmp("_out.tres");
	return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	if (!gdre_fuzz_write(in_path, data, size)) {
		return 0;
	}
	ResourceCompatLoader::to_text(String::utf8(in_path.c_str()), String::utf8(out_path.c_str()));
	unlink(out_path.c_str());
	return 0;
}
