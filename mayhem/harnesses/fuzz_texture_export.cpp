// Compiled texture (.ctex Godot 4 / .stex Godot 3 / .tex Godot 2) -> PNG through the module's
// TextureExporter::export_file, the exporter project recovery runs on every imported texture.
// Reaches compat/texture_loader_compat.cpp, image_parser_v2.cpp, webp_compat and
// exporters/texture_exporter.cpp + utility/image_saver.cpp. The first input byte picks the file
// extension the loaders dispatch on; the rest is the file.
#include "gdre_fuzz_common.h"
#include "modules/gdsdecomp/exporters/texture_exporter.h"

static const char *const exts[] = { ".ctex", ".stex", ".tex" };
static std::string in_paths[3], out_path;

extern "C" int LLVMFuzzerInitialize(int *, char ***) {
	gdre_fuzz_init_engine();
	for (int i = 0; i < 3; i++) {
		in_paths[i] = gdre_fuzz_tmp(exts[i]);
	}
	out_path = gdre_fuzz_tmp("_out.png");
	return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	if (size < 1) {
		return -1;
	}
	const std::string &in_path = in_paths[data[0] % 3];
	if (!gdre_fuzz_write(in_path, data + 1, size - 1)) {
		return 0;
	}
	Ref<TextureExporter> exporter;
	exporter.instantiate();
	exporter->export_file(String::utf8(out_path.c_str()), String::utf8(in_path.c_str()));
	unlink(out_path.c_str());
	unlink(in_path.c_str());
	return 0;
}
