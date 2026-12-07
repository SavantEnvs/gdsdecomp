# Known-answer tests for gdsdecomp, run with: godot --headless --path <fuzzproj> --script gdre_test.gd -- <repo repo_root>
# Uses upstream's own fixtures (tests/test_scripts, tests/test_files). Prints one "RESULT <name> PASS|FAIL"
# line per check; mayhem/test.sh counts them.
extends SceneTree

var repo_root := ""

func result(name: String, ok: bool, detail := ""):
	print("RESULT %s %s %s" % [name, "PASS" if ok else "FAIL", detail])

func check_gdc(dir: String, ver: String, script_name: String):
	var gdc_path := repo_root.path_join(dir).path_join(script_name + ".gdc")
	var gd_path := repo_root.path_join(dir).path_join(script_name + ".gd")
	var decomp = GDScriptDecomp.create_decomp_for_version(ver)
	if decomp == null:
		result("decompile_%s_%s" % [ver, script_name], false, "no decompiler")
		return
	var gdc := FileAccess.get_file_as_bytes(gdc_path)
	var err = decomp.decompile_byte_code(gdc_path)
	var code: String = decomp.get_script_text()
	# The decompiled text must recompile to exactly the shipped bytecode (round trip) ...
	var recompiled: PackedByteArray = decomp.compile_code_string(code)
	result("decompile_roundtrip_%s_%s" % [ver, script_name], err == OK and code.length() > 0 and recompiled == gdc, "len=%d" % code.length())
	# ... and the original source must compile to it too.
	var orig_compiled: PackedByteArray = decomp.compile_code_string(FileAccess.get_file_as_string(gd_path))
	result("compile_source_%s_%s" % [ver, script_name], orig_compiled == gdc, "")
	result("test_bytecode_%s_%s" % [ver, script_name], decomp.test_bytecode(gdc) == 0, "")

func check_res(dir: String, res_name: String, expect: Array):
	var src := repo_root.path_join(dir).path_join(res_name + ".res")
	var tmp := OS.get_environment("TMPDIR")
	if tmp == "":
		tmp = "/tmp"
	var dst := tmp.path_join("gdre_test_%d_%s.tres" % [OS.get_process_id(), res_name])
	var err = ResourceCompatLoader.to_text(src, dst)
	var txt := FileAccess.get_file_as_string(dst)
	var ok := err == OK and txt.length() > 0
	for e in expect:
		if not txt.contains(e):
			ok = false
	result("bin_to_txt_%s_%s" % [dir.get_file(), res_name], ok, "len=%d" % txt.length())
	# and back: the text form must convert to a binary resource that converts to the same text
	var bin := dst.get_basename() + "_rt.res"
	var err2 = ResourceCompatLoader.to_binary(dst, bin)
	var dst2 := dst.get_basename() + "_rt.tres"
	ResourceCompatLoader.to_text(bin, dst2)
	var txt2 := FileAccess.get_file_as_string(dst2)
	result("txt_bin_roundtrip_%s_%s" % [dir.get_file(), res_name], err2 == OK and txt2.length() > 0 and txt2 == txt, "")
	for f in [dst, bin, dst2]:
		DirAccess.remove_absolute(f)

func _init():
	var args := OS.get_cmdline_user_args()
	repo_root = args[0] if args.size() > 0 else "."
	for s in ["main", "hud", "mob", "player"]:
		check_gdc("tests/test_scripts/4.4/code", "4.4.0", s)
	for d in ["tests/test_files/4.4", "tests/test_files/4.7"]:
		check_res(d, "simple_resource", ["[gd_resource type=\"Resource\"", "[resource]", "name = \"Simple Test Resource\""])
		check_res(d, "resource_with_deps", ["[ext_resource path=\"res://simple_resource.tres\"", "name = \"Dependency Resource\"", "name = \"Resource With Dependencies\"", "metadata/test = SubResource("])
	quit(0)
