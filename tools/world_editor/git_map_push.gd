extends Reference

const CUSTOM_DIR := "levels/custom"

static func project_root() -> String:
	return ProjectSettings.globalize_path("res://").rstrip("/\\")

static func to_repo_path(res_path: String) -> String:
	var path := res_path
	if path.begins_with("res://"):
		path = path.substr(6)
	return path.replace("\\", "/")

static func can_push() -> bool:
	if not OS.has_feature("editor"):
		return false
	var output := []
	var code := OS.execute("git", ["--version"], true, output)
	return code == 0

static func push_map(res_path: String) -> Dictionary:
	var result := {"ok": false, "message": ""}
	if not OS.has_feature("editor"):
		result.message = "Push only works in the Godot editor"
		return result
	var rel := to_repo_path(res_path)
	if not rel.begins_with(CUSTOM_DIR + "/") or rel.find("..") != -1:
		result.message = "Refusing path outside levels/custom/"
		return result
	var root := project_root()
	if not _git_ok(root, ["rev-parse", "--is-inside-work-tree"]):
		result.message = "Not a git repository"
		return result
	var files := [rel]
	var import_rel := rel + ".import"
	var import_abs := root.rstrip("/\\") + "/" + import_rel
	if File.new().file_exists(import_abs):
		files.append(import_rel)
	for file_path in files:
		var add := _git_run(root, ["add", "--", file_path])
		if add.code != 0:
			result.message = "git add failed: %s" % add.text
			return result
	var status := _git_run(root, ["status", "--porcelain", "--"] + files)
	if status.code != 0:
		result.message = "git status failed: %s" % status.text
		return result
	if status.text.strip_edges() == "":
		var push_only := _git_run(root, ["push"])
		if push_only.code != 0:
			result.message = "Nothing to commit; push failed: %s" % push_only.text
			return result
		result.ok = true
		result.message = "Nothing to commit; push ok"
		return result
	var name := rel.get_file().get_basename()
	var commit := _git_run(root, ["commit", "-m", "Update custom map %s" % name])
	if commit.code != 0:
		result.message = "git commit failed: %s" % commit.text
		return result
	var push := _git_run(root, ["push"])
	if push.code != 0:
		result.message = "git push failed: %s" % push.text
		return result
	result.ok = true
	result.message = "Pushed %s" % rel
	return result

static func _git_ok(root: String, args: Array) -> bool:
	return _git_run(root, args).code == 0

static func _git_run(root: String, args: Array) -> Dictionary:
	var output := []
	var full := ["-C", root] + args
	var code := OS.execute("git", full, true, output)
	var text := ""
	for line in output:
		text += str(line) + "\n"
	return {"code": code, "text": text.strip_edges()}
