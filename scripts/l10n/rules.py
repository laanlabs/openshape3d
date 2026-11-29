"""Which plain string literals are shown to people. See classify.py."""
import re

# Whole folders / files that speak a protocol or a file format, not to a person.
SKIP_FILES = re.compile(r"^(Agent/|Diagnostics/|Kernel/OCCT/OCCTBridge|Rendering/)")

# The literal is the argument of one of these: never shown as prose.
SKIP_CALLEES = {
    "accessibilityIdentifier", "NSLog", "print", "debugPrint", "precondition", "preconditionFailure",
    "assert", "assertionFailure", "fatalError", "Logger", "os_log", "log", "trace",
    "UserDefaults", "string", "bool", "integer", "double", "object", "set", "removeObject", "register",
    "appendingPathComponent", "appendingPathExtension", "url", "hasPrefix", "hasSuffix", "contains",
    "components", "split", "replacingOccurrences", "range", "firstRange", "setValue", "addValue",
    "Image", "UIImage", "NSImage", "Color", "UIColor", "UIFont", "Font", "custom", "Notification",
    "NSPredicate", "NSRegularExpression", "Regex", "CharacterSet", "DispatchQueue", "OSSignposter",
    "getenv", "launchEnvironment", "environment", "Selector", "NSClassFromString", "UTType",
    "decode", "encode", "container", "CodingKeys", "AppStorage", "SceneStorage", "forKey",
    "first", "ptr", "int", "floats", "structDef", "props", "pair", "idName", "entries", "descendants",
    "corrupted", "malformed", "brokenRef", "badBundle", "data", "Data", "unsupported",
    "mark", "gizmoDebug", "reset", "makeLabel", "BugAttachment", "chunk", "matches", "attributes",
    "all", "Array", "dataCorruptedError", "text", "in", "Set", "skippedNotice",
    "kernelFailure", "kernel", "MaterialPreset", "EnvironmentPreset", "LMark", "LKey",
}
SKIP_LABELS = {
    "systemImage", "systemName", "named", "forKey", "key", "id", "identifier", "accessibilityID",
    "accessibilityIdentifier", "sliderID", "valueID", "format", "forResource", "withExtension", "ofType",
    "forHTTPHeaderField", "icon", "symbol", "image", "imageName", "category", "subsystem", "table",
    "rawValue", "tag", "op", "kind", "type", "path", "pathExtension", "fileExtension", "ext",
    "dateFormat", "separator", "terminator", "of", "with", "by", "prefix", "suffix", "verbatim", "context",
}


# Files that write or read a file format: their literals are the format.
FORMAT_FILES = re.compile(
    r"^Kernel/(DXFKit|DrawingExport|SVGKit|ThreeMF|USDZExporter|OBJExporter|GLBExporter|BlendImporter|"
    r"FreeCADKit|OCCT/KernelCapture|ExportAppearance|DeviationPreview|ZstdDecoder|Inflate|STLKit|PLYKit|"
    r"ProjectArchive|ExpressionEvaluator.swift:regex)|^Assistant/(GeminiWire|OpenAIWire|AssistantWire|AssistantTools)|"
    r"^App/(BugReporting|WebHandoff)")

# Shown to people when it is the argument of one of these.
WRAP_CALLEES = {
    "showNotice", "statusPill", "reportFailure", "fail", "notice", "kernelRefused", "kernelFailure",
    "noTargetMatched", "refused", "failed", "failure", "BarHint", "ToolbarLabel", "sectionHeader",
    "emptyRow", "header", "toggleItem", "constraintItem", "sketchTool", "modifyItem", "booleanItem",
    "sliderRow", "slider", "decalSlider", "paletteIcon", "MaterialPreset", "EnvironmentPreset", "Sample",
    "FeatureRow", "FeatureOption", "MeasurementRow", "FeatureScalar", "ToolItem", "ToolGroup",
    "CommandBlocker", "AppCommand", "Problem", "SelectThroughCandidate", "FeatureNode", "kernel",
    "Text", "Button", "Label", "Toggle", "Picker", "Section", "LabeledContent", "TextField", "Menu",
    "navigationTitle", "accessibilityLabel", "accessibilityHint", "accessibilityValue", "help", "alert",
    "confirmationDialog", "copy", "bodyPicker", "deviationSection", "deviationColumn", "logoMenu",
    "checkRow", "uniqueName", "uniqueSketchName", "uniqueImageName", "uniqueSymbolName", "row", "pickRow",
    "ItemRowView", "MeshExportOptionsSheet", "beginDecal", "unsupportedFormat", "problem",
}
# ... or assigned to one of these.
WRAP_ASSIGNED = re.compile(
    r"\b(errorMessage|notice|problem|status|refusal|importErrorMessage|loadWarning|blendPreviewFailure|"
    r"versionSavedNotice|validationMessage|errors\[v\.id\])\s*=\s*$|\b(let|var) title(: String)?\s*=\s*$")
WRAP_LABELS = {
    "title", "message", "label", "detail", "blurb", "note", "placeholder", "prerequisite", "hint",
    "subtitle", "text", "prompt", "reason", "footer", "caption", "tooltip", "help", "value",
}
# ... or when it is produced inside a member with one of these names.
WRAP_SCOPES = re.compile(
    r"(?i)(title|label|displayname|message|hint|errordescription|instruction|refusal|summary|notes|"
    r"blocker|what|verb|text|prerequisite|explanation|tooltip|caption|describe|description|prompt|"
    r"keyplaceholder|unitnote|drawingviewname|mirrorplaneoptions|selected)$")
SKIP_SCOPES = re.compile(r"^(debugSeedIfRequested|usableName|name|company|outcome)$")


def looks_like_text(lit) -> bool:
    t = lit.static_text
    if not re.search(r"[A-Za-z]{2}", t):
        return False
    stripped = t.strip()
    # camelCase, snake_case, dotted.names, paths, single lowercase words: identifiers
    if re.fullmatch(r"[a-z][A-Za-z0-9_.\-/:]*", stripped):
        return False
    if re.fullmatch(r"[A-Z0-9_]+", stripped) and len(stripped) > 3 and "_" in stripped:
        return False
    if re.fullmatch(r"[A-Za-z]+[A-Z][a-z]+[A-Za-z]*", stripped) and " " not in stripped:
        return False          # PascalCase identifier (accessibility ids)
    return True


def decide(lit, rel) -> tuple[str, str]:
    if not looks_like_text(lit):
        return "skip", "not text"
    path = str(rel)
    if SKIP_FILES.match(path):
        return "skip", "protocol file"
    if re.search(r"@available|#warning|#error|#if|^\s*case\s+\w+\s*=\s*$", lit.before):
        return "skip", "attribute or raw value"
    if lit.callee == "Sample" and lit.label == "name":
        return "skip", "sample name"
    if FORMAT_FILES.match(path):
        return "skip", "format file"
    if lit.callee in SKIP_CALLEES:
        return "skip", "callee " + lit.callee
    if lit.label in SKIP_LABELS:
        return "skip", "label " + lit.label
    if re.search(r"(==|!=|case)\s*$", lit.before) or re.search(r"forKey: \.\w+\) \?\? $", lit.before):
        return "skip", "compared or decoded"
    if SKIP_SCOPES.match(lit.scope) and not lit.callee:
        return "skip", "scope " + lit.scope
    if WRAP_ASSIGNED.search(lit.before):
        return "wrap", "assigned"
    if lit.callee in WRAP_CALLEES or lit.callee.endswith("Command") or lit.label in WRAP_LABELS:
        return "wrap", "callee/label"
    if WRAP_SCOPES.search(lit.scope):
        return "wrap", "scope " + lit.scope
    return "review", ""
