"""Validate the Nightfall shader/VFX source ledger against checked-in Godot sources."""

import hashlib
import json
import re
from pathlib import Path, PurePosixPath

SCHEMA_VERSION = 1
CATEGORIES = {"material", "environment", "hud", "vfx"}
SHADER_TYPES = {"spatial", "canvas_item"}
UNIFORM_TYPES = {
    "float", "int", "uint", "bool",
    "vec2", "vec3", "vec4", "ivec2", "ivec3", "ivec4", "uvec2", "uvec3", "uvec4",
    "bvec2", "bvec3", "bvec4", "mat2", "mat3", "mat4",
    "sampler2D", "sampler3D", "samplerCube",
}
HEX_DIGITS = set("0123456789abcdef")
SHADER_KEYS = {
    "path", "category", "role", "shader_type", "render_modes", "uniforms",
    "consumers", "bytes", "sha256", "budget",
}
TOP_KEYS = {"schema_version", "status", "rights", "directory", "bundle_budget", "shaders"}
COMMENT_RE = re.compile(r"/\*.*?\*/|//[^\n]*", re.S)
STRING_RE = re.compile(r'"(?:\\.|[^"\\])*"')
REFERENCE_RE = re.compile(r"""(?:preload|load)\(\s*["']res://([^"']+\.gdshader)["']\s*\)""")
PARAMETER_RE = re.compile(r"""set_shader_parameter\(\s*["']([^"']+)["']""")


class EffectError(ValueError):
    pass


def _unique_properties(pairs):
    data = {}
    for key, value in pairs:
        if key in data:
            raise EffectError(f"duplicate JSON property: {key}")
        data[key] = value
    return data


def read_json(path):
    path = Path(path)
    try:
        return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_unique_properties)
    except (OSError, ValueError) as exc:
        raise EffectError(f"{path}: {exc}") from exc


def _is_int(value):
    return isinstance(value, int) and not isinstance(value, bool)


def _positive_int(value):
    return _is_int(value) and value > 0


def _identifier(value):
    return isinstance(value, str) and value[:1].isalnum() and all(c.isalnum() or c in "._-" for c in value)


def _is_sha256(value):
    return isinstance(value, str) and len(value) == 64 and set(value) <= HEX_DIGITS


def _safe_relative(value):
    if not isinstance(value, str) or not value:
        return False
    path = PurePosixPath(value)
    return not path.is_absolute() and ".." not in path.parts and str(path) == value


def parse_shader(text, context="shader"):
    if not isinstance(text, str) or not text.strip():
        raise EffectError(f"{context}: empty shader")
    source = COMMENT_RE.sub(lambda match: "\n" * match.group(0).count("\n"), text)
    code = STRING_RE.sub("\"\"", source)
    for opener, closer, label in (("{", "}", "braces"), ("(", ")", "parentheses"), ("[", "]", "brackets")):
        depth = 0
        for char in code:
            if char == opener:
                depth += 1
            elif char == closer:
                depth -= 1
                if depth < 0:
                    raise EffectError(f"{context}: unbalanced {label}")
        if depth != 0:
            raise EffectError(f"{context}: unbalanced {label}")

    type_matches = list(re.finditer(r"\bshader_type\b[^;]*;", source))
    if len(type_matches) != 1 or source.count("shader_type") != 1:
        raise EffectError(f"{context}: expected exactly one shader_type declaration")
    type_match = re.fullmatch(r"shader_type\s+(\w+)\s*;", type_matches[0].group(0).strip())
    if type_match is None:
        raise EffectError(f"{context}: malformed shader_type declaration")
    shader_type = type_match.group(1)
    if shader_type not in SHADER_TYPES:
        raise EffectError(f"{context}: unsupported shader_type {shader_type}")

    modes = set()
    mode_matches = list(re.finditer(r"\brender_mode\b[^;]*;", source))
    if source.count("render_mode") != len(mode_matches):
        raise EffectError(f"{context}: malformed render_mode declaration")
    for match in mode_matches:
        mode_match = re.fullmatch(r"render_mode\s+([^;]+);", match.group(0).strip())
        if mode_match is None:
            raise EffectError(f"{context}: malformed render_mode declaration")
        for token in mode_match.group(1).split(","):
            token = token.strip()
            if not re.fullmatch(r"[a-z_][a-z0-9_]*", token):
                raise EffectError(f"{context}: invalid render_mode token {token!r}")
            if token in modes:
                raise EffectError(f"{context}: duplicate render_mode {token}")
            modes.add(token)

    uniforms = {}
    uniform_matches = list(re.finditer(r"\buniform\b[^;]*;", source))
    if source.count("uniform") != len(uniform_matches):
        raise EffectError(f"{context}: malformed uniform declaration")
    for match in uniform_matches:
        statement = match.group(0).strip()
        uniform_match = re.fullmatch(
            r"uniform\s+(\w+)\s+(\w+)\s*(?::\s*(.+?))?\s*(?:=\s*(.+?))?\s*;", statement)
        if uniform_match is None:
            raise EffectError(f"{context}: malformed uniform declaration {statement!r}")
        uniform_type, name, hint, default = uniform_match.groups()
        if uniform_type not in UNIFORM_TYPES:
            raise EffectError(f"{context}: unsupported uniform type {uniform_type}")
        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name):
            raise EffectError(f"{context}: invalid uniform name {name!r}")
        if name in uniforms:
            raise EffectError(f"{context}: duplicate uniform {name}")
        if hint is not None and not hint.strip():
            raise EffectError(f"{context}: empty uniform hint for {name}")
        if default is not None and not default.strip():
            raise EffectError(f"{context}: empty uniform default for {name}")
        uniforms[name] = uniform_type
    return {"shader_type": shader_type, "render_modes": sorted(modes), "uniforms": uniforms}


def _validate_spec_shape(spec):
    if not isinstance(spec, dict) or set(spec) != TOP_KEYS:
        raise EffectError("shader spec must contain exactly the top-level keys")
    if spec["schema_version"] != SCHEMA_VERSION:
        raise EffectError("unsupported schema_version")
    for key in ("status", "rights"):
        if not isinstance(spec[key], str) or not spec[key].strip():
            raise EffectError(f"missing {key}")
    if not _safe_relative(spec["directory"]):
        raise EffectError("invalid directory path")
    budget = spec["bundle_budget"]
    if not isinstance(budget, dict) or set(budget) != {"shaders", "uniforms", "bytes"} or any(
            not _positive_int(budget[key]) for key in budget):
        raise EffectError("invalid bundle_budget")
    shaders = spec["shaders"]
    if not isinstance(shaders, dict) or not shaders:
        raise EffectError("missing shaders")
    for shader_id, entry in shaders.items():
        if not _identifier(shader_id) or not isinstance(entry, dict) or set(entry) != SHADER_KEYS:
            raise EffectError(f"invalid shader entry {shader_id!r}")
        context = shader_id
        if not _safe_relative(entry["path"]) or PurePosixPath(entry["path"]).suffix != ".gdshader":
            raise EffectError(f"{context}: invalid shader path")
        if entry["category"] not in CATEGORIES:
            raise EffectError(f"{context}: invalid category")
        if not isinstance(entry["role"], str) or not entry["role"].strip():
            raise EffectError(f"{context}: missing role")
        if entry["shader_type"] not in SHADER_TYPES:
            raise EffectError(f"{context}: invalid shader_type")
        modes = entry["render_modes"]
        if not isinstance(modes, list) or any(not isinstance(token, str) for token in modes) or \
                modes != sorted(set(modes)):
            raise EffectError(f"{context}: invalid render_modes")
        uniforms = entry["uniforms"]
        if not isinstance(uniforms, dict) or any(
                not isinstance(name, str) or value not in UNIFORM_TYPES for name, value in uniforms.items()):
            raise EffectError(f"{context}: invalid uniforms")
        consumers = entry["consumers"]
        if not isinstance(consumers, list) or not consumers or any(
                not _safe_relative(name) or PurePosixPath(name).suffix != ".gd" for name in consumers) or \
                consumers != sorted(set(consumers)):
            raise EffectError(f"{context}: invalid consumers")
        if not _positive_int(entry["bytes"]) or not _is_sha256(entry["sha256"]):
            raise EffectError(f"{context}: invalid bytes or sha256")
        budget = entry["budget"]
        if not isinstance(budget, dict) or set(budget) != {"bytes"} or not _positive_int(budget["bytes"]):
            raise EffectError(f"{context}: invalid output budget")


def _script_text(directory, relative, context):
    path = directory / relative
    if not path.is_file():
        raise EffectError(f"{context}: missing script {relative}")
    try:
        return path.read_text(encoding="utf-8")
    except OSError as exc:
        raise EffectError(f"{context}: cannot read script {relative}: {exc}") from exc


def validate_effects(spec_path, repo_root):
    spec = read_json(spec_path)
    _validate_spec_shape(spec)
    repo_root = Path(repo_root)
    directory = repo_root / spec["directory"]
    if not directory.is_dir():
        raise EffectError(f"missing shader directory {directory}")

    discovered = {path.relative_to(repo_root).as_posix() for path in directory.rglob("*.gdshader")}
    declared = {entry["path"] for entry in spec["shaders"].values()}
    if len(declared) != len(spec["shaders"]):
        raise EffectError("duplicate shader path in ledger")
    orphan = sorted(discovered - declared)
    if orphan:
        raise EffectError(f"unregistered shader source: {orphan[0]}")
    missing = sorted(declared - discovered)
    if missing:
        raise EffectError(f"missing shader source: {missing[0]}")

    scripts = {}
    references = {}
    parameters = {}
    for script in sorted(directory.rglob("*.gd")):
        relative = script.relative_to(directory).as_posix()
        try:
            text = script.read_text(encoding="utf-8")
        except OSError as exc:
            raise EffectError(f"cannot read script {relative}: {exc}") from exc
        scripts[relative] = text
        for referenced in REFERENCE_RE.findall(text):
            ref_path = PurePosixPath(referenced)
            if ref_path.is_absolute() or ".." in ref_path.parts or \
                    not (directory / referenced).is_file():
                raise EffectError(f"{relative}: missing or invalid shader reference res://{referenced}")
            references.setdefault(referenced, set()).add(relative)
        found = PARAMETER_RE.findall(text)
        if found:
            parameters[relative] = found

    results = {}
    total_uniforms = 0
    total_bytes = 0
    global_parameters = set()
    for shader_id, entry in spec["shaders"].items():
        context = shader_id
        path = repo_root / entry["path"]
        if not path.is_file():
            raise EffectError(f"{context}: missing shader source {entry['path']}")
        try:
            data = path.read_bytes()
            parsed = parse_shader(data.decode("utf-8"), context)
        except (OSError, UnicodeDecodeError) as exc:
            raise EffectError(f"{context}: cannot read shader source: {exc}") from exc
        if parsed["shader_type"] != entry["shader_type"]:
            raise EffectError(f"{context}: shader_type does not match source")
        if parsed["render_modes"] != entry["render_modes"]:
            raise EffectError(f"{context}: render_modes do not match source")
        if parsed["uniforms"] != entry["uniforms"]:
            raise EffectError(f"{context}: uniforms do not match source")
        if len(data) != entry["bytes"]:
            raise EffectError(f"{context}: bytes {len(data)} do not match {entry['bytes']}")
        if len(data) > entry["budget"]["bytes"]:
            raise EffectError(f"{context}: bytes {len(data)} exceeds budget {entry['budget']['bytes']}")
        digest = hashlib.sha256(data).hexdigest()
        if digest != entry["sha256"]:
            raise EffectError(f"{context}: source sha256 mismatch")
        res_path = PurePosixPath(entry["path"]).relative_to(PurePosixPath(spec["directory"])).as_posix()
        expected_consumers = sorted(references.get(res_path, set()))
        for consumer in entry["consumers"]:
            if consumer not in scripts:
                raise EffectError(f"{context}: missing consumer script {consumer}")
        if entry["consumers"] != expected_consumers:
            raise EffectError(
                f"{context}: consumers {entry['consumers']} do not match direct references {expected_consumers}")
        local = set(parsed["uniforms"])
        global_parameters |= local
        results[shader_id] = {
            "path": entry["path"], "category": entry["category"], "shader_type": parsed["shader_type"],
            "render_modes": parsed["render_modes"], "uniforms": parsed["uniforms"],
            "consumers": entry["consumers"], "bytes": len(data), "sha256": digest,
        }
        total_uniforms += len(parsed["uniforms"])
        total_bytes += len(data)

    for script, names in parameters.items():
        direct = {shader_id for shader_id, entry in spec["shaders"].items() if script in entry["consumers"]}
        allowed = set()
        for shader_id in direct:
            allowed |= set(results[shader_id]["uniforms"])
        if direct:
            for name in names:
                if name not in allowed:
                    raise EffectError(f"{script}: set_shader_parameter({name!r}) is not declared by referenced shaders")
        for name in names:
            if name not in global_parameters:
                raise EffectError(f"{script}: set_shader_parameter({name!r}) is not declared by any shader")

    bundle = {"shaders": len(spec["shaders"]), "uniforms": total_uniforms, "bytes": total_bytes}
    budget = spec["bundle_budget"]
    for key in ("shaders", "uniforms", "bytes"):
        if bundle[key] > budget[key]:
            raise EffectError(f"bundle {key} {bundle[key]} exceeds budget {budget[key]}")
    return {"outputs": results, "bundle": bundle}
