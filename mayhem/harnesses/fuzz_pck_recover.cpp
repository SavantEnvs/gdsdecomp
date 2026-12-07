// Game pack (.pck / embedded pack / .zip / .apk) -> recovered project: the --recover CLI path.
// GDRESettings::load_project() parses the pack directory, project config and bytecode version, then
// ImportExporter::export_imports() runs every resource exporter (scenes, textures, translations,
// scripts...) on the pack's files, as upstream's test_gdre_project_loading.cpp does. Reaches
// utility/gdre_packed_source.cpp, pcfg_loader, import_info, import_exporter and the compat loaders.
// The project is unloaded and the output dir removed after every input, so nothing carries over.
#include "gdre_fuzz_common.h"
#include "modules/gdsdecomp/utility/common.h"
#include "modules/gdsdecomp/utility/gdre_settings.h"
#include "modules/gdsdecomp/utility/import_exporter.h"

static std::string in_path, out_dir;

extern "C" int LLVMFuzzerInitialize(int *, char ***) {
	gdre_fuzz_init_engine();
	in_path = gdre_fuzz_tmp(".pck");
	out_dir = gdre_fuzz_tmp("_recovered");
	return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
	if (!gdre_fuzz_write(in_path, data, size)) {
		return 0;
	}
	GDRESettings *settings = GDRESettings::get_singleton();
	String out = String::utf8(out_dir.c_str());
	if (settings->load_project({ String::utf8(in_path.c_str()) }, false) == OK) {
		ImportExporter import_exporter;
		import_exporter.export_imports(out, {});
	}
	settings->unload_project();
	gdre::rimraf(out);
	unlink(in_path.c_str());
	return 0;
}
